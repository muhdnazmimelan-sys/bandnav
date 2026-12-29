#if DEBUG
import Foundation
import NavCore

/// Plans real trips around Malaysia for the simulator check on GitHub.
/// Not part of the installed app.
enum MalaysiaCheck {
    private static let trips: [(from: Coord, to: Destination, expected: Coord)] = [
        // Within a city, between states, and in Sabah and Sarawak.
        (Coord(3.1579, 101.7116), .point(Coord(3.1340, 101.6860), name: "KLCC > KL Sentral"), Coord(3.1340, 101.6860)),
        (Coord(3.1579, 101.7116), .point(Coord(5.4141, 100.3288), name: "Kuala Lumpur > George Town"), Coord(5.4141, 100.3288)),
        (Coord(6.1254, 102.2381), .point(Coord(5.3302, 103.1408), name: "Kota Bharu > Kuala Terengganu"), Coord(5.3302, 103.1408)),
        (Coord(1.5577, 110.3440), .point(Coord(2.2870, 111.8305), name: "Kuching > Sibu"), Coord(2.2870, 111.8305)),
        (Coord(5.9804, 116.0735), .point(Coord(5.8394, 118.1172), name: "Kota Kinabalu > Sandakan"), Coord(5.8394, 118.1172)),
        // Place names far from the rider: the search must not be stuck near home.
        (Coord(1.4627, 103.7630), .text("Menara Kuala Lumpur"), Coord(3.1528, 101.7038)),
        (Coord(3.1579, 101.7116), .text("Hospital Pulau Pinang"), Coord(5.4170, 100.3110)),
    ]

    @MainActor
    static func run() async -> String {
        var lines: [String] = []
        for trip in trips {
            do {
                let plan = try await Router.plan(from: trip.from, to: trip.to, mode: .car)
                let miss = Geo.distance(plan.route.path.last!, trip.expected)
                let straight = Geo.distance(trip.from, trip.expected)
                let ok = miss < 3_000 && plan.route.length >= straight * 0.95 && plan.route.length < straight * 3
                lines.append("\(ok ? "OK" : "FAILED") | \(plan.name) | \(BandMessage.distance(plan.route.length))"
                    + " | \(ContentView.minutes(plan.route.duration)) | \(plan.route.steps.count) arahan"
                    + " | \(Int(miss)) m dari sasaran")
            } catch {
                lines.append("FAILED | \(trip.to.name) | \(error.localizedDescription)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
#endif
