import Foundation

/// Thin JSON client for the license server.
struct LicenseAPIClient {
    let baseURL: URL
    var timeout: TimeInterval = LicenseConfig.requestTimeout

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = iso.date(from: raw) { return date }
            iso.formatOptions = [.withInternetDateTime]
            if let date = iso.date(from: raw) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "bad date \(raw)")
        }
        return decoder
    }

    func activate(key: String, deviceID: String, deviceName: String) async throws -> LicenseActivationResponse {
        let data = try await post(
            path: "/api/license/activate",
            body: ["key": key, "device_id": deviceID, "device_name": deviceName]
        )
        do {
            return try decoder.decode(LicenseActivationResponse.self, from: data)
        } catch {
            throw LicenseError.invalidResponse
        }
    }

    func validate(token: String, deviceID: String) async throws -> LicenseValidationResponse {
        let data = try await post(
            path: "/api/license/validate",
            body: ["token": token, "device_id": deviceID]
        )
        do {
            return try decoder.decode(LicenseValidationResponse.self, from: data)
        } catch {
            throw LicenseError.invalidResponse
        }
    }

    private func post(path: String, body: [String: String]) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LicenseError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw LicenseError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errorCode = (try? JSONDecoder().decode(LicenseErrorBody.self, from: data))?.error
            switch errorCode {
            case "invalid_key": throw LicenseError.invalidKey
            case "expired": throw LicenseError.expired
            case "revoked": throw LicenseError.revoked
            case "device_limit": throw LicenseError.deviceLimit
            default: throw LicenseError.server(errorCode ?? "http_\(http.statusCode)")
            }
        }
        return data
    }
}
