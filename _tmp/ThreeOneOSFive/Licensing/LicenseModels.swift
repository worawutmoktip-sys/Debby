import Foundation

/// Response from `POST /api/license/activate`.
struct LicenseActivationResponse: Codable {
    let token: String
    let key: String
    let expiresAt: Date?
    let maxDevices: Int
    let deviceID: String
}

/// Response from `POST /api/license/validate`.
struct LicenseValidationResponse: Codable {
    let valid: Bool
    let key: String?
    let expiresAt: Date?
    let revoked: Bool?
}

/// Error body returned by the license server.
struct LicenseErrorBody: Codable {
    let error: String
    let message: String?
}

enum LicenseError: LocalizedError, Equatable {
    case notConfigured
    case network
    case invalidKey
    case expired
    case revoked
    case deviceLimit
    case server(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "license.error.not_configured"
        case .network: return "license.error.network"
        case .invalidKey: return "license.error.invalid_key"
        case .expired: return "license.error.expired"
        case .revoked: return "license.error.revoked"
        case .deviceLimit: return "license.error.device_limit"
        case .server: return "license.error.server"
        case .invalidResponse: return "license.error.invalid_response"
        }
    }
}

/// Verified activation, stored in the Keychain.
struct LicenseSession: Codable {
    var token: String
    var key: String
    var expiresAt: Date?
    var deviceID: String
    var activatedAt: Date
}
