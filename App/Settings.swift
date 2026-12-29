import Foundation
import Security

enum TravelMode: String, CaseIterable, Identifiable {
    case car, motorcycle, walk
    var id: String { rawValue }
    var title: String {
        switch self {
        case .car: return "Kereta"
        case .motorcycle: return "Motosikal"
        case .walk: return "Jalan kaki"
        }
    }
    /// Early-warning distances in metres.
    var warnings: [Double] { self == .walk ? [80] : [500, 200] }
}

enum Prefs {
    static let modeKey = "mode", arrowsKey = "arrows"
    static var mode: TravelMode {
        TravelMode(rawValue: UserDefaults.standard.string(forKey: modeKey) ?? "") ?? .car
    }
    static var arrows: Bool { UserDefaults.standard.bool(forKey: arrowsKey) }
}

/// The Google key is kept in the Keychain, on this phone only.
enum GoogleKey {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "bandnav",
        kSecAttrAccount as String: "google-routes-key",
    ]

    static func load() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty
        else { return nil }
        return s
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        SecItemDelete(base as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        var q = base
        q[kSecValueData as String] = Data(trimmed.utf8)
        // Readable while locked, because rerouting happens with the phone in a pocket.
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
