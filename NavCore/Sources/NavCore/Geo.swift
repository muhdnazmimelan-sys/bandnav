import Foundation

public struct Coord: Equatable, Hashable, Sendable {
    public var lat: Double
    public var lng: Double

    public init(_ lat: Double, _ lng: Double) {
        self.lat = lat
        self.lng = lng
    }

    public var isValid: Bool { abs(lat) <= 90 && abs(lng) <= 180 }
}

public enum Geo {
    static let earthRadius = 6_371_000.0

    public static func distance(_ a: Coord, _ b: Coord) -> Double {
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLng = (b.lng - a.lng) * .pi / 180
        let h = pow(sin(dLat / 2), 2)
            + cos(a.lat * .pi / 180) * cos(b.lat * .pi / 180) * pow(sin(dLng / 2), 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Compass bearing from a to b, 0..<360.
    public static func bearing(_ a: Coord, _ b: Coord) -> Double {
        let p1 = a.lat * .pi / 180, p2 = b.lat * .pi / 180
        let dLng = (b.lng - a.lng) * .pi / 180
        let y = sin(dLng) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dLng)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    /// Closest point on segment ab to p: fraction along ab (0...1) and distance in metres.
    static func project(_ p: Coord, onto a: Coord, _ b: Coord) -> (t: Double, offset: Double) {
        let k = Double.pi / 180 * earthRadius
        let c = cos(p.lat * .pi / 180)
        let ax = (a.lng - p.lng) * k * c, ay = (a.lat - p.lat) * k
        let bx = (b.lng - p.lng) * k * c, by = (b.lat - p.lat) * k
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        let t = len2 == 0 ? 0 : max(0, min(1, -(ax * dx + ay * dy) / len2))
        let x = ax + t * dx, y = ay + t * dy
        return (t, (x * x + y * y).squareRoot())
    }

    /// Google encoded polyline (precision 5).
    public static func decodePolyline(_ encoded: String) -> [Coord] {
        var out: [Coord] = []
        var lat = 0, lng = 0
        var it = encoded.utf8.makeIterator()

        func next() -> Int? {
            var result = 0, shift = 0
            while let byte = it.next() {
                let v = Int(byte) - 63
                guard v >= 0, shift < 40 else { return nil }
                result |= (v & 0x1f) << shift
                shift += 5
                if v < 0x20 { return (result & 1) == 1 ? ~(result >> 1) : result >> 1 }
            }
            return nil
        }

        while let dLat = next(), let dLng = next() {
            lat += dLat
            lng += dLng
            out.append(Coord(Double(lat) / 1e5, Double(lng) / 1e5))
        }
        return out
    }
}
