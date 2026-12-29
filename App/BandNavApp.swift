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
