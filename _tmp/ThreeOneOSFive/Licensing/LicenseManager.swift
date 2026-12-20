import SwiftUI

/// Observable license state shared by the activation screen and Settings.
@MainActor
final class LicenseManager: ObservableObject {
    enum State: Equatable {
        case checking
        case locked
        case unlocked
        case disabled // no server configured
    }

    @Published private(set) var state: State
    @Published private(set) var session: LicenseSession?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isBusy = false
    @Published private(set) var lastCheckedAt: Date?

    private var hasRevalidated = false

    init() {
        let stored = LicenseKeychain.load()
        session = stored
        if !LicenseConfig.isConfigured {
            state = .disabled
        } else if let stored {
            state = .unlocked
        } else {
            state = .locked
        }
    }

    var isConfigured: Bool { LicenseConfig.isConfigured }

    var isUnlocked: Bool {
        state == .unlocked || state == .disabled
    }

    /// Called when the app becomes active. Re-checks an existing session
    /// at most once per launch and once per `revalidateInterval`.
    func revalidateIfNeeded() {
        guard LicenseConfig.isConfigured, let session else { return }
        if hasRevalidated { return }
        if let lastCheckedAt, Date().timeIntervalSince(lastCheckedAt) < LicenseConfig.revalidateInterval {
            return
        }
        hasRevalidated = true
        Task { await revalidate(session) }
    }

    func activate(key: String) async {
        guard let baseURL = LicenseConfig.baseURL else {
            errorMessage = LicenseError.notConfigured.errorDescription
            return
        }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isBusy = true
        errorMessage = nil
        defer { isBusy = false }

        do {
            let response = try await LicenseAPIClient(baseURL: baseURL).activate(
                key: trimmed,
                deviceID: LicenseDevice.identifier,
                deviceName: LicenseDevice.displayName
            )
            let newSession = LicenseSession(
                token: response.token,
                key: response.key,
                expiresAt: response.expiresAt,
                deviceID: response.deviceID,
                activatedAt: Date()
            )
            try LicenseKeychain.save(newSession)
            session = newSession
            lastCheckedAt = Date()
            state = .unlocked
        } catch let error as LicenseError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = LicenseError.invalidResponse.errorDescription
        }
    }

    func revalidate(_ current: LicenseSession? = nil) async {
        guard let baseURL = LicenseConfig.baseURL, let current = current ?? session else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let response = try await LicenseAPIClient(baseURL: baseURL).validate(
                token: current.token,
                deviceID: LicenseDevice.identifier
            )
            lastCheckedAt = Date()
            if response.valid {
                var updated = current
                updated.expiresAt = response.expiresAt ?? current.expiresAt
                try? LicenseKeychain.save(updated)
                session = updated
                state = .unlocked
            } else {
                signOutLocally()
            }
        } catch LicenseError.network {
            // Offline: keep the stored session so the app still opens.
            lastCheckedAt = Date()
        } catch LicenseError.revoked, LicenseError.expired {
            signOutLocally()
        } catch {
            // Server trouble: do not lock the user out.
            lastCheckedAt = Date()
        }
    }

    func signOut() {
        signOutLocally()
    }

    private func signOutLocally() {
        LicenseKeychain.delete()
        session = nil
        lastCheckedAt = nil
        hasRevalidated = false
        state = LicenseConfig.isConfigured ? .locked : .disabled
    }
}
