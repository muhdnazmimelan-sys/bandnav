import Foundation

public enum Maneuver: String, Sendable {
    case straight, slightLeft, left, sharpLeft, slightRight, right, sharpRight
    case uTurn, roundabout, merge, arrive

    /// Short text for the band. Plain letters, because the band's font may lack arrows.
    public var label: String {
        switch self {
        case .straight: return "TERUS"
        case .slightLeft: return "SERONG KIRI"
        case .left: return "KIRI"
        case .sharpLeft: return "KIRI TAJAM"
        case .slightRight: return "SERONG KANAN"
        case .right: return "KANAN"
        case .sharpRight: return "KANAN TAJAM"
        case .uTurn: return "PUSING U"
        case .roundabout: return "BULATAN"
        case .merge: return "MASUK LALUAN"
        case .arrive: return "SAMPAI"
        }
    }

    public var arrow: String {
        switch self {
        case .straight, .merge: return "↑"
        case .slightLeft: return "↖"
        case .left, .sharpLeft: return "←"
        case .slightRight: return "↗"
        case .right, .sharpRight: return "→"
        case .uTurn: return "↓"
        case .roundabout: return "○"
        case .arrive: return "●"
        }
    }

    /// Maps a Google Routes API `maneuver` value. Nil when Google gives none.
    public init?(google: String?) {
        guard let g = google, g != "MANEUVER_UNSPECIFIED" else { return nil }
        if g.hasPrefix("ROUNDABOUT") { self = .roundabout; return }
        if g.hasPrefix("UTURN") { self = .uTurn; return }
        switch g {
        case "TURN_SLIGHT_LEFT", "RAMP_LEFT", "FORK_LEFT": self = .slightLeft
        case "TURN_LEFT": self = .left
        case "TURN_SHARP_LEFT": self = .sharpLeft
        case "TURN_SLIGHT_RIGHT", "RAMP_RIGHT", "FORK_RIGHT": self = .slightRight
        case "TURN_RIGHT": self = .right
        case "TURN_SHARP_RIGHT": self = .sharpRight
        case "MERGE": self = .merge
        default: self = .straight
        }
    }

    /// Turn direction from the change in heading, in degrees (-180...180, right is positive).
    public init(turnAngle a: Double) {
        switch a {
        case ..<(-160): self = .uTurn
        case ..<(-120): self = .sharpLeft
        case ..<(-45): self = .left
        case ..<(-20): self = .slightLeft
        case ...20: self = .straight
        case ...45: self = .slightRight
        case ...120: self = .right
        case ...160: self = .sharpRight
        default: self = .uTurn
        }
    }
}

/// One leg as a routing service reports it: the instruction applies at the START of `path`.
public struct RawStep: Sendable {
    public var path: [Coord]
    public var instruction: String
    public var maneuver: Maneuver?

    public init(path: [Coord], instruction: String, maneuver: Maneuver? = nil) {
        self.path = path
        self.instruction = instruction
        self.maneuver = maneuver
    }

    /// Apple's docs don't say whether an instruction belongs to the start or the end of its leg.
    /// The final "arrive" instruction tells us: if that leg has length, you arrive at its end,
    /// so every instruction sits at the end and must move one leg later to match `RawStep`.
    public static func aligned(_ steps: [RawStep]) -> [RawStep] {
        guard let last = steps.last else { return steps }
        let length = zip(last.path, last.path.dropFirst()).reduce(0) { $0 + Geo.distance($1.0, $1.1) }
        guard length >= 1 else { return steps }
        var out = steps
        for i in out.indices {
            out[i].instruction = i == 0 ? "" : steps[i - 1].instruction
            out[i].maneuver = i == 0 ? nil : steps[i - 1].maneuver
        }
        return out
    }
}

public struct Step: Equatable, Sendable {
    public let maneuver: Maneuver
    public let instruction: String
    /// Metres from the start of the route to where this manoeuvre happens.
    public let at: Double
}

public struct Route: Sendable {
    public let path: [Coord]
    /// Metres from the start to each point of `path`.
    public let cumulative: [Double]
    public let steps: [Step]
    /// Expected travel time in seconds, as given by the routing service.
    public let duration: Double
    public var length: Double { cumulative.last ?? 0 }

    public init?(rawSteps: [RawStep], duration: Double) {
        var path: [Coord] = []
        var cumulative: [Double] = []
        var starts: [(index: Int, raw: RawStep)] = []

        for raw in rawSteps where !raw.path.isEmpty {
            // Consecutive legs share a point; the manoeuvre sits on that shared point.
            starts.append((path.last == raw.path[0] ? path.count - 1 : path.count, raw))
            for c in raw.path where c != path.last {
                cumulative.append(path.last.map { cumulative.last! + Geo.distance($0, c) } ?? 0)
                path.append(c)
            }
        }
        guard path.count >= 2 else { return nil }

        var steps: [Step] = []
        for (n, start) in starts.enumerated() {
            let i = min(start.index, path.count - 1)
            // The first leg only says "head north"; there is no turn to announce.
            if n == 0 || cumulative[i] < 1 { continue }
            // Apple ends with an empty-length "arrive" leg; we add our own below.
            if cumulative[cumulative.count - 1] - cumulative[i] < 1 { continue }
            let m = start.raw.maneuver
                ?? Route.guess(start.raw.instruction, path: path, cumulative: cumulative, at: i)
            // Apple can leave an instruction blank; "straight on" with no text is not worth a buzz.
            if start.raw.instruction.isEmpty && m == .straight { continue }
            steps.append(Step(maneuver: m, instruction: start.raw.instruction, at: cumulative[i]))
        }
        steps.append(Step(maneuver: .arrive, instruction: "Destinasi", at: cumulative.last!))

        self.path = path
        self.cumulative = cumulative
        self.steps = steps
        self.duration = duration
    }

    /// Used when the service gives no manoeuvre type (Apple): read the turn off the road shape,
    /// comparing points about 25 m either side so tiny kinks at the junction don't matter.
    static func guess(_ text: String, path: [Coord], cumulative: [Double], at i: Int) -> Maneuver {
        let t = text.lowercased()
        if ["roundabout", "bulatan", "bundaran"].contains(where: t.contains) { return .roundabout }
        var a = i, b = i
        while a > 0 && cumulative[i] - cumulative[a] < 25 { a -= 1 }
        while b < path.count - 1 && cumulative[b] - cumulative[i] < 25 { b += 1 }
        guard a < i, b > i else { return .straight }
        var d = Geo.bearing(path[i], path[b]) - Geo.bearing(path[a], path[i])
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return Maneuver(turnAngle: d)
    }
}

extension Step {
    /// For the "send a test" button.
    public static let sample = Step(maneuver: .left, instruction: "Ujian BandNav: Jalan Contoh", at: 0)
}
