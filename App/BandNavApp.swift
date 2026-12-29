import NavCore
import SwiftUI

@main
struct BandNavApp: App {
    @StateObject private var session = NavSession()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                #if DEBUG
                .onAppear {
                    let env = ProcessInfo.processInfo.environment
                    if let to = env["BANDNAV_DEMO"].flatMap(MapsLink.coordinate) {
                        session.demo(to: to, start: env["BANDNAV_START"] == "1")
                    }
                    if env["BANDNAV_MALAYSIA"] == "1" {
                        Task {
                            let report = await MalaysiaCheck.run()
                            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                            try? report.write(to: dir.appendingPathComponent("malaysia.txt"), atomically: true, encoding: .utf8)
                        }
                    }
                }
                #endif
                .onOpenURL { url in
                    // bandnav://go?link=<Google Maps link>. Only prepares a route;
                    // the rider still has to press Start.
                    guard let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "link" })?.value else { return }
                    session.prepare(link)
                }
        }
    }
}
