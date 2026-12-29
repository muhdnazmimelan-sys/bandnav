import Foundation

public enum Destination: Equatable, Sendable {
    case point(Coord, name: String?)
    case text(String)

    public var name: String {
        switch self {
        case let .point(c, name): return name ?? String(format: "%.5f, %.5f", c.lat, c.lng)
        case let .text(t): return t
        }
    }
}

/// Reads a destination out of whatever Google Maps' Share button gives.
public enum MapsLink {
    public static func firstURL(in text: String) -> URL? {
        for word in text.split(whereSeparator: \.isWhitespace) {
            if let u = URL(string: String(word)), u.scheme == "https" || u.scheme == "http" { return u }
        }
        return nil
    }

    /// Short links hold no location; they must be opened to learn the full address.
    public static func isShort(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host == "maps.app.goo.gl" || host == "goo.gl"
    }

    public static func isGoogle(_ url: URL) -> Bool {
        if isShort(url) { return true }
        let labels = (url.host?.lowercased() ?? "").split(separator: ".")
        // google.com, www.google.com.my, maps.google.co.id ... but not google.com.example.org
        guard let i = labels.firstIndex(of: "google") else { return false }
        let suffix = labels[(i + 1)...]
        return suffix.count == 1 || (suffix.count == 2 && ["com", "co"].contains(suffix.first!))
    }

    public static func coordinate(_ s: String) -> Coord? {
        let parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]) else { return nil }
        let c = Coord(a, b)
        return c.isValid ? c : nil
    }

    public static func parse(_ url: URL) -> Destination? {
        guard isGoogle(url), !isShort(url),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = decode(parts.percentEncodedPath)
        let segments = path.split(separator: "/").map(String.init)
        func after(_ key: String) -> String? {
            guard let i = segments.firstIndex(of: key), i + 1 < segments.count else { return nil }
            let s = segments[i + 1]
            return s.hasPrefix("@") || s.hasPrefix("data=") ? nil : s
        }
        let place = after("place")

        // !3d<lat>!4d<lng> is the pin itself. In a directions link the last one is the destination.
        if let c = pin(in: path) {
            return .point(c, name: place.flatMap { coordinate($0) == nil ? $0 : nil })
        }
        let query = parts.percentEncodedQueryItems ?? []
        for key in ["destination", "daddr", "q", "query"] {
            if let raw = query.first(where: { $0.name == key })?.value {
                let v = decode(raw)
                if !v.isEmpty { return destination(v) }
            }
        }
        if let i = segments.firstIndex(of: "dir") {
            let stops = segments[(i + 1)...].prefix { !$0.hasPrefix("@") && !$0.hasPrefix("data=") }
            if stops.count >= 2, let last = stops.last { return destination(last) }
        }
        if let s = place ?? after("search") { return destination(s) }
        // Last resort: the centre of the map view, which is near the place but not exact.
        if let view = segments.first(where: { $0.hasPrefix("@") }) {
            let nums = view.dropFirst().split(separator: ",").prefix(2).joined(separator: ",")
            if let c = coordinate(nums) { return .point(c, name: nil) }
        }
        return nil
    }

    private static func destination(_ s: String) -> Destination {
        coordinate(s).map { .point($0, name: nil) } ?? .text(s)
    }

    private static func decode(_ s: String) -> String {
        let spaced = s.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    private static func pin(in s: String) -> Coord? {
        let re = try! NSRegularExpression(pattern: #"!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)"#)
        guard let m = re.matches(in: s, range: NSRange(s.startIndex..., in: s)).last,
              let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s),
              let lat = Double(s[a]), let lng = Double(s[b]) else { return nil }
        let c = Coord(lat, lng)
        return c.isValid ? c : nil
    }
}
