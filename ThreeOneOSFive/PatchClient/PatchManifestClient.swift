import Foundation
import CryptoKit

/// One published patch version, as served by `GET /api/patch/manifest.json`.
struct PatchManifest: Codable, Equatable {
    let version: String
    let filename: String?
    let sha256: String?
    let updatedAt: String?
    let minAppVersion: String?
    let url: String?
    let size: Int?
    let notes: String?
    let requireLicense: Bool?

    enum CodingKeys: String, CodingKey {
        case version, filename, sha256, size, notes, url
        case updatedAt = "updated_at"
        case minAppVersion = "min_app_version"
        case requireLicense = "require_license"
    }

    var isUsable: Bool {
        guard let filename, !filename.isEmpty, let sha256, sha256.count == 64 else { return false }
        return true
    }
}

enum PatchUpdateError: LocalizedError, Equatable {
    case notConfigured
    case network
    case badManifest
    case appTooOld
    case unauthorized
    case downloadFailed
    case hashMismatch
    case installFailed

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "patch.error.not_configured"
        case .network: return "patch.error.network"
        case .badManifest: return "patch.error.bad_manifest"
        case .appTooOld: return "patch.error.app_too_old"
        case .unauthorized: return "patch.error.unauthorized"
        case .downloadFailed: return "patch.error.download_failed"
        case .hashMismatch: return "patch.error.hash_mismatch"
        case .installFailed: return "patch.error.install_failed"
        }
    }
}

/// Compares dotted versions: "1.10.0" > "1.9.2".
func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
    let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
    let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
    for index in 0..<max(left.count, right.count) {
        let a = index < left.count ? left[index] : 0
        let b = index < right.count ? right[index] : 0
        if a != b { return a < b ? .orderedAscending : .orderedDescending }
    }
    return .orderedSame
}

/// Async client for the patch manifest and patch file download.
struct PatchManifestClient {
    let baseURL: URL
    /// License token, sent as `Authorization: Bearer` when the server requires it.
    var licenseToken: String?

    func fetchManifest() async throws -> PatchManifest {
        var request = URLRequest(url: baseURL.appendingPathComponent("/api/patch/manifest.json"))
        request.timeoutInterval = LicenseConfig.requestTimeout
        if let licenseToken { request.setValue("Bearer \(licenseToken)", forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw PatchUpdateError.network }
        guard let http = response as? HTTPURLResponse else { throw PatchUpdateError.network }
        if http.statusCode == 401 { throw PatchUpdateError.unauthorized }
        guard http.statusCode == 200 else { throw PatchUpdateError.network }
        guard let manifest = try? JSONDecoder().decode(PatchManifest.self, from: data) else {
            throw PatchUpdateError.badManifest
        }
        return manifest
    }

    func download(_ manifest: PatchManifest) async throws -> Data {
        guard let urlString = manifest.url, let url = URL(string: urlString) else {
            throw PatchUpdateError.downloadFailed
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        if let licenseToken { request.setValue("Bearer \(licenseToken)", forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw PatchUpdateError.network }
        guard let http = response as? HTTPURLResponse else { throw PatchUpdateError.downloadFailed }
        if http.statusCode == 401 { throw PatchUpdateError.unauthorized }
        guard http.statusCode == 200 else { throw PatchUpdateError.downloadFailed }
        return data
    }
}

extension Data {
    var sha256Hex: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
}
