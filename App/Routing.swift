import Foundation
import MapKit
import NavCore

struct NavError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Plan {
    let id = UUID()
    let route: Route
    let name: String
    let source: Source

    enum Source: String {
        case google = "Google Maps"
        case apple = "Apple Maps"
    }

    /// Google's terms don't allow its routes on another company's map, and our map is Apple's.
    var canShowMap: Bool { source == .apple }
}

enum Destinations {
    /// Accepts a Google Maps link (short or full), "lat,lng", or a place name.
    static func read(_ input: String) async throws -> Destination {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw NavError("Masukkan pautan Google Maps atau nama tempat.") }
        guard var url = MapsLink.firstURL(in: text) else {
            return MapsLink.coordinate(text).map { .point($0, name: nil) } ?? .text(text)
        }
        guard MapsLink.isGoogle(url) else { throw NavError("Itu bukan pautan Google Maps.") }
        if MapsLink.isShort(url) {
            // URLSession follows the redirect; the final address holds the place.
            let (_, response) = try await URLSession.shared.data(from: url)
            url = response.url ?? url
        }
        guard let d = MapsLink.parse(url) else {
            throw NavError("Lokasi tidak dijumpai dalam pautan itu. Cuba taip nama tempat.")
        }
        return d
    }
}

@MainActor
enum Router {
    static func plan(from: Coord, to: Destination, mode: TravelMode) async throws -> Plan {
        if let key = GoogleKey.load() {
            return try await google(from: from, to: to, mode: mode, key: key)
        }
        return try await apple(from: from, to: to, mode: mode)
    }

    // MARK: Google Routes API

    private struct Reply: Decodable {
        struct R: Decodable { let duration: String?; let legs: [Leg]? }
        struct Leg: Decodable { let steps: [S]? }
        struct S: Decodable { let polyline: P?; let navigationInstruction: I? }
        struct P: Decodable { let encodedPolyline: String? }
        struct I: Decodable { let maneuver: String?; let instructions: String? }
        struct E: Decodable { let message: String? }
        let routes: [R]?
        let error: E?
    }

    private static func google(from: Coord, to: Destination, mode: TravelMode, key: String) async throws -> Plan {
        func latLng(_ c: Coord) -> [String: Any] {
            ["location": ["latLng": ["latitude": c.lat, "longitude": c.lng]]]
        }
        let destination: [String: Any]
        switch to {
        case let .point(c, _): destination = latLng(c)
        case let .text(t): destination = ["address": t]
        }
        var body: [String: Any] = ["origin": latLng(from), "destination": destination, "languageCode": "ms"]
        switch mode {
        case .car: body["travelMode"] = "DRIVE"
        case .motorcycle: body["travelMode"] = "TWO_WHEELER"
        case .walk: body["travelMode"] = "WALK"
        }
        // Google rejects a traffic preference for walking.
        if mode != .walk { body["routingPreference"] = "TRAFFIC_AWARE" }

        var req = URLRequest(url: URL(string: "https://routes.googleapis.com/directions/v2:computeRoutes")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue("routes.duration,routes.legs.steps.polyline.encodedPolyline,routes.legs.steps.navigationInstruction",
                     forHTTPHeaderField: "X-Goog-FieldMask")
        // Lets the key be restricted to this app in Google Cloud.
        req.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")

        let (data, _) = try await URLSession.shared.data(for: req)
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if let e = reply.error { throw NavError("Google: \(e.message ?? "ralat tidak diketahui")") }

        let raw = (reply.routes?.first?.legs ?? []).flatMap { $0.steps ?? [] }.map { s in
            RawStep(path: Geo.decodePolyline(s.polyline?.encodedPolyline ?? ""),
                    // Google puts extra notes on later lines; the band only has room for the first.
                    instruction: s.navigationInstruction?.instructions?
                        .split(separator: "\n").first.map(String.init) ?? "",
                    maneuver: Maneuver(google: s.navigationInstruction?.maneuver))
        }
        let seconds = Double(reply.routes?.first?.duration?.dropLast() ?? "") ?? 0
        guard let route = Route(rawSteps: raw, duration: seconds) else {
            throw NavError("Google tidak menjumpai laluan ke situ.")
        }
        return Plan(route: route, name: to.name, source: .google)
    }

    // MARK: Apple (no key needed)

    private static func apple(from: Coord, to: Destination, mode: TravelMode) async throws -> Plan {
        let origin = CLLocationCoordinate2D(latitude: from.lat, longitude: from.lng)
        let item: MKMapItem
        var name = to.name
        switch to {
        case let .point(c, _):
            item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: c.lat, longitude: c.lng)))
        case let .text(t):
            let search = MKLocalSearch.Request()
            search.naturalLanguageQuery = t
            search.region = MKCoordinateRegion(center: origin, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
            guard let found = try await MKLocalSearch(request: search).start().mapItems.first else {
                throw NavError("Tempat \"\(t)\" tidak dijumpai.")
            }
            item = found
            // Show what was actually matched, so a wrong match is noticed before starting.
            name = [found.name, found.placemark.title].compactMap { $0 }.joined(separator: " – ")
        }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        req.destination = item
        req.transportType = mode == .walk ? .walking : .automobile
        guard let r = try await MKDirections(request: req).calculate().routes.first else {
            throw NavError("Tiada laluan dijumpai ke situ.")
        }
        let raw = r.steps.map { RawStep(path: coords($0.polyline), instruction: $0.instructions) }
        guard let route = Route(rawSteps: RawStep.aligned(raw), duration: r.expectedTravelTime) else {
            throw NavError("Tiada laluan dijumpai ke situ.")
        }
        return Plan(route: route, name: name, source: .apple)
    }

    private static func coords(_ line: MKPolyline) -> [Coord] {
        var out = [CLLocationCoordinate2D](repeating: .init(), count: line.pointCount)
        line.getCoordinates(&out, range: NSRange(location: 0, length: line.pointCount))
        return out.map { Coord($0.latitude, $0.longitude) }
    }
}
