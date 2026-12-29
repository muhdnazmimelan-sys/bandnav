import Combine
import CoreLocation
import Foundation
import NavCore

@MainActor
final class NavSession: NSObject, ObservableObject {
    enum Phase {
        case idle
        case busy(String)
        case ready(Plan)
        case navigating(Plan)
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var progress: NavProgress?
    @Published private(set) var lastMessage: BandMessage?
    @Published private(set) var fix: CLLocation?
    @Published private(set) var rerouting = false
    @Published var error: String?

    private let location = CLLocationManager()
    private let notifier = Notifier()
    private var engine: NavEngine?
    private var work: Task<Void, Never>?
    private var reroute: Task<Void, Never>?

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        location.pausesLocationUpdatesAutomatically = false
    }

    // MARK: Actions

    func prepare(_ input: String) {
        stop()
        phase = .busy("Mencari laluan...")
        work = Task {
            do {
                guard await notifier.requestPermission() else {
                    throw NavError("Benarkan notifikasi untuk BandNav dalam Settings. Tanpanya band tidak menerima arahan.")
                }
                let destination = try await Destinations.read(input)
                let here = try await currentPosition()
                let plan = try await Router.plan(from: here, to: destination, mode: Prefs.mode)
                try Task.checkCancellation()
                phase = .ready(plan)
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                self.error = error.localizedDescription
            }
        }
    }

    func start() {
        guard case let .ready(plan) = phase else { return }
        // Keeps GPS running with the phone locked. Must be set while the app is on screen.
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()
        engine = NavEngine(route: plan.route, warnings: Prefs.mode.warnings)
        progress = engine?.progress
        phase = .navigating(plan)
        if let fix { handle(fix) }
    }

    func stop() {
        work?.cancel()
        reroute?.cancel()
        reroute = nil
        rerouting = false
        engine = nil
        progress = nil
        lastMessage = nil
        fix = nil
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        phase = .idle
    }

    func sendTest() {
        Task {
            guard await notifier.requestPermission() else {
                error = "Notifikasi BandNav dimatikan dalam Settings."
                return
            }
            let step = Step.sample
            notifier.send(.make(for: .announce(step: step, distance: 200), arrows: Prefs.arrows), after: 5)
        }
    }

    #if DEBUG
    /// Used by the simulator check on GitHub: a real Apple route and simulated GPS, without the
    /// notification prompt that nobody is there to answer. Not part of the installed app.
    func demo(to: Coord, start go: Bool) {
        Task {
            var report: String
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            do {
                let plan = try await Router.plan(from: try await currentPosition(), to: .point(to, name: "Demo"), mode: .car)
                report = plan.route.steps.map { "\(Int($0.at)) m | \($0.maneuver) | \($0.instruction)" }
                    .joined(separator: "\n")
                try plan.route.path.map { "\($0.lat),\($0.lng)" }.joined(separator: "\n")
                    .write(to: dir.appendingPathComponent("path.txt"), atomically: true, encoding: .utf8)
                phase = .ready(plan)
                if go { start() }
            } catch { report = "FAILED: \(error)" }
            try? report.write(to: dir.appendingPathComponent("route.txt"), atomically: true, encoding: .utf8)
            // Log what the band would have been sent.
            var log: [String] = []
            for await m in $lastMessage.values {
                guard let m else { continue }
                log.append("\(m.title) | \(m.body)")
                try? log.joined(separator: "\n")
                    .write(to: dir.appendingPathComponent("drive.txt"), atomically: true, encoding: .utf8)
            }
        }
    }
    #endif

    // MARK: Location

    private func currentPosition() async throws -> Coord {
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        location.startUpdatingLocation()
        for _ in 0..<120 {   // up to 30 seconds, including the permission prompt
            switch location.authorizationStatus {
            case .denied, .restricted: throw NavError("Benarkan lokasi untuk BandNav dalam Settings.")
            default: break
            }
            if let fix { return Coord(fix.coordinate.latitude, fix.coordinate.longitude) }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw NavError("Isyarat GPS belum diterima. Cuba di kawasan terbuka.")
    }

    private func handle(_ l: CLLocation) {
        fix = l
        guard case let .navigating(plan) = phase, engine != nil else { return }
        let here = Coord(l.coordinate.latitude, l.coordinate.longitude)
        let events = engine!.update(here, accuracy: l.horizontalAccuracy, speed: max(0, l.speed))
        progress = engine!.progress
        for event in events {
            let message = BandMessage.make(for: event, arrows: Prefs.arrows)
            lastMessage = message
            notifier.send(message)
            switch event {
            case .announce: break
            case .offRoute: startReroute(plan)
            case .arrived:
                stop()
                lastMessage = message
                return
            }
        }
    }

    /// Keeps trying until it works, because a dead spot with no data is common on the road.
    private func startReroute(_ old: Plan) {
        guard reroute == nil, let end = old.route.path.last else { return }
        rerouting = true
        reroute = Task {
            defer {
                if !Task.isCancelled {
                    reroute = nil
                    rerouting = false
                }
            }
            while !Task.isCancelled {
                if let fix {
                    let here = Coord(fix.coordinate.latitude, fix.coordinate.longitude)
                    let new = try? await Router.plan(from: here, to: .point(end, name: old.name), mode: Prefs.mode)
                    if Task.isCancelled { return }
                    if let new {
                        engine = NavEngine(route: new.route, warnings: Prefs.mode.warnings)
                        progress = engine?.progress
                        phase = .navigating(new)
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }
}

extension NavSession: CLLocationManagerDelegate {
    // The manager is created on the main thread, so its callbacks arrive there too.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        MainActor.assumeIsolated {
            // Skip old cached positions and very rough ones.
            guard abs(l.timestamp.timeIntervalSinceNow) < 10, (0...100).contains(l.horizontalAccuracy) else { return }
            handle(l)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if case .idle = phase { return }
            location.startUpdatingLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Temporary signal loss also lands here; iOS keeps trying by itself.
    }
}
