import Foundation

/// Text shown on the band. The important part goes first because the screen is small.
public struct BandMessage: Equatable, Sendable {
    public let title: String
    public let body: String

    public static func distance(_ m: Double) -> String {
        if m >= 9_950 { return "\(Int((m / 1000).rounded())) km" }
        if m >= 950 { return String(format: "%.1f km", m / 1000) }
        let step = m >= 100 ? 50.0 : 10.0
        return "\(Int(max(10, (m / step).rounded() * step))) m"
    }

    public static func make(for event: NavEvent, arrows: Bool) -> BandMessage {
        switch event {
        case let .announce(step, d):
            let name = arrows ? "\(step.maneuver.arrow) \(step.maneuver.label)" : step.maneuver.label
            let title = d <= 45 ? "\(name) SEKARANG" : "\(name) \(distance(d))"
            return BandMessage(title: title, body: step.instruction)
        case .arrived:
            return BandMessage(title: "SAMPAI", body: "Anda sudah tiba di destinasi.")
        case .offRoute:
            return BandMessage(title: "TERSASAR", body: "Mengira laluan baharu...")
        }
    }
}
