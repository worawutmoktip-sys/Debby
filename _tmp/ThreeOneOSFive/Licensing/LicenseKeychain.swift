import Foundation
import Security
import UIKit

/// Keychain storage for the verified license session.
enum LicenseKeychain {
    private static let service = "com.3105.licensing.session"
    private static let account = "license-session"

    static func save(_ session: LicenseSession) throws {
        let data = try JSONEncoder().encode(session)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else {
            throw LicenseError.server("keychain")
        }
        var item = query
        attributes.forEach { item[$0.key] = $0.value }
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw LicenseError.server("keychain")
        }
    }

    static func load() -> LicenseSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(LicenseSession.self, from: data)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Stable per-device identifier used for device binding.
///
/// Uses `identifierForVendor`, which survives app restarts and updates but
/// changes if every app from the same vendor is uninstalled. The server sees
/// this value, not a hardware UDID (which iOS does not expose to apps).
enum LicenseDevice {
    static var identifier: String {
        if let stored = UserDefaults.standard.string(forKey: "license.deviceID"), !stored.isEmpty {
            return stored
        }
        let raw = UIDevice.current.identifierForVendor?.uuidString
            ?? UUID().uuidString
        UserDefaults.standard.set(raw, forKey: "license.deviceID")
        return raw
    }

    static var displayName: String {
        "\(UIDevice.current.model) · iOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion).\(ProcessInfo.processInfo.operatingSystemVersion.minorVersion)"
    }
}
