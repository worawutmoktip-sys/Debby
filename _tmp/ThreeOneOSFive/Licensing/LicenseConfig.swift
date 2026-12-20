import Foundation

/// Static licensing configuration.
///
/// `baseURL` is read from Info.plist (`LicenseAPIBaseURL`) so each build can
/// point at a different server without touching code. Add the key to
/// Info.plist, for example:
///
///     <key>LicenseAPIBaseURL</key>
///     <string>https://license.example.com</string>
///
/// Leave it empty to run the app without the license gate (development).
enum LicenseConfig {
    static let infoPlistBaseURLKey = "LicenseAPIBaseURL"

    /// Re-check an existing session at most this often when the app opens.
    static let revalidateInterval: TimeInterval = 60 * 60 * 12

    /// Network timeout for license calls.
    static let requestTimeout: TimeInterval = 15

    static var baseURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: infoPlistBaseURLKey) as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        return url
    }

    /// When no server is configured, the gate is disabled (useful for
    /// simulator builds and local development).
    static var isConfigured: Bool { baseURL != nil }
}
