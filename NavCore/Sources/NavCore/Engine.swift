import Foundation

public enum NavEvent: Equatable, Sendable {
    /// Tell the rider about `step`, now `distance` metres ahead.
    case announce(step: Step, distance: Double)
    case arrived
    case offRoute
}

public struct NavProgress: Equatable, Sendable {
    public var next: Step
    public var distanceToNext: Double
    public var remaining: Double
    public var remainingTime: Double
}

/// Follows a route from GPS fixes and decides when to alert. No timers and no iOS types,
/// so it can be tested by feeding it positions.
public struct NavEngine: Sendable {
    public let route: Route
    /// Early-warning distances in metres, largest first.
    public let warnings: [Double]
    public private(set) var progress: NavProgress

    private var along = 0.0
    private var segment = 0
    private var stepIndex = 0
    private var stage = -1          // tightest warning already given for the current step
    private var badFixes = 0
    private var finished = false

    public init(route: Route, warnings: [Double] = [500, 200]) {
        self.route = route
        self.warnings = warnings.sorted(by: >)
        self.progress = NavProgress(next: route.steps[0], distanceToNext: route.steps[0].at,
                                 remaining: route.length, remainingTime: route.duration)
    }

    /// - Parameters:
    ///   - accuracy: horizontal accuracy in metres
    ///   - speed: metres per second, 0 if unknown
    public mutating func update(_ p: Coord, accuracy: Double, speed: Double) -> [NavEvent] {
        guard !finished, accuracy >= 0, accuracy <= 100 else { return [] }

        let hit = locate(p)
        if hit.offset > max(40, accuracy * 1.5) {
            badFixes += 1
            // One stray fix is noise. Three in a row is a wrong turn.
            if badFixes == 3 { return [.offRoute] }
            return []
        }
        badFixes = 0
        along = max(along, hit.along)
        segment = hit.segment

        let remaining = route.length - along
        if remaining < 25 {
            finished = true
            progress = NavProgress(next: route.steps.last!, distanceToNext: 0, remaining: 0, remainingTime: 0)
            return [.arrived]
        }

        var isNewStep = stage == -1
        while stepIndex < route.steps.count - 1 && route.steps[stepIndex].at <= along + 5 {
            stepIndex += 1
            isNewStep = true
        }
        if isNewStep { stage = 0 }

        let step = route.steps[stepIndex]
        let distance = step.at - along
        progress = NavProgress(next: step, distanceToNext: distance, remaining: remaining,
                            remainingTime: route.length > 0 ? route.duration * remaining / route.length : 0)

        // The final "now" alert comes about 5 seconds early, and never later than 30 m.
        let limits = warnings + [max(30, max(0, speed) * 5)]
        let reached = limits.filter { distance <= $0 }.count
        if isNewStep || reached > stage {
            stage = max(stage, reached)
            return [.announce(step: step, distance: distance)]
        }
        return []
    }

    /// Nearest place on the route. Looks near the last position first so that a road the route
    /// uses twice doesn't make progress jump, then falls back to everything still ahead.
    private func locate(_ p: Coord) -> (segment: Int, along: Double, offset: Double) {
        func search(_ range: Range<Int>, limit: Double) -> (segment: Int, along: Double, offset: Double) {
            var best = (segment: segment, along: along, offset: Double.infinity)
            for i in range {
                if route.cumulative[i] > limit { break }
                let r = Geo.project(p, onto: route.path[i], route.path[i + 1])
                if r.offset < best.offset {
                    let len = route.cumulative[i + 1] - route.cumulative[i]
                    best = (i, route.cumulative[i] + r.t * len, r.offset)
                }
            }
            return best
        }
        let ahead = segment..<(route.path.count - 1)
        let near = search(ahead, limit: along + 300)
        return near.offset <= 40 ? near : search(ahead, limit: .infinity)
    }
}
