import Foundation
import SwiftUI

/// Checks, downloads and installs patch updates without ever breaking the app:
/// download to temp -> verify sha256 -> move into place -> keep one backup.
@MainActor
final class PatchUpdater: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate(String)
        case downloading(String)
        case updated(String)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var installedVersion: String?
    @Published private(set) var availableVersion: String?

    /// File the app actually uses, e.g. "AIM BODY FM.3105".
    private let activeFilename: String
    private let licenseManager: LicenseManager
    private var didAutoCheck = false

    private init(activeFilename: String, licenseManager: LicenseManager) {
        self.activeFilename = activeFilename
        self.licenseManager = licenseManager
        self.installedVersion = Self.readInstalledVersion()
    }

    /// Shared updater used by the app.
    static let shared: PatchUpdater = {
        let manager = LicenseManager() // only read the stored token
        return PatchUpdater(activeFilename: "patch.3105", licenseManager: manager)
    }()

    // MARK: Directories

    private static var supportDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("3105Patch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var activeURL: URL { Self.supportDirectory.appendingPathComponent(activeFilename) }
    private var backupURL: URL { Self.supportDirectory.appendingPathComponent(activeFilename + ".backup") }
    private var versionURL: URL { Self.supportDirectory.appendingPathComponent("version.json") }
    private var tempURL: URL { FileManager.default.temporaryDirectory.appendingPathComponent("patch-\(UUID().uuidString).tmp") }

    private static func readInstalledVersion() -> String? {
        guard let data = try? Data(contentsOf: supportDirectory.appendingPathComponent("version.json")),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return info["version"] as? String
    }

    // MARK: Public API

    /// Called at app launch; checks at most once per launch.
    func checkOnLaunch() {
        guard !didAutoCheck else { return }
        didAutoCheck = true
        Task { await checkForUpdate() }
    }

    /// Manual "check again" button.
    func checkForUpdate() async {
        guard LicenseConfig.isConfigured, let baseURL = LicenseConfig.baseURL else {
            status = .idle
            return
        }
        status = .checking
        let token = licenseManager.session?.token
        let client = PatchManifestClient(baseURL: baseURL, licenseToken: token)
        do {
            let manifest = try await client.fetchManifest()
            availableVersion = manifest.version
            guard manifest.isUsable else {
                status = .upToDate(installedVersion ?? "0.0.0")
                return
            }
            if let minApp = manifest.minAppVersion,
               compareVersions(Self.appVersion, minApp) == .orderedAscending {
                status = .failed(PatchUpdateError.appTooOld.errorDescription ?? "")
                return
            }
            if let installed = installedVersion,
               compareVersions(manifest.version, installed) != .orderedDescending {
                status = .upToDate(installed)
                return
            }
            status = .downloading(manifest.version)
            let data = try await client.download(manifest)
            guard data.sha256Hex == manifest.sha256?.lowercased() else {
                throw PatchUpdateError.hashMismatch
            }
            try install(data: data, manifest: manifest)
            status = .updated(manifest.version)
        } catch let error as PatchUpdateError {
            fallback(error)
        } catch {
            fallback(.network)
        }
    }

    // MARK: Install

    private func install(data: Data, manifest: PatchManifest) throws {
        let fm = FileManager.default
        try data.write(to: tempURL, options: .atomic)

        // Keep exactly one backup of the previous working file.
        if fm.fileExists(atPath: activeURL.path) {
            if fm.fileExists(atPath: backupURL.path) { try? fm.removeItem(at: backupURL) }
            try? fm.copyItem(at: activeURL, to: backupURL)
        }
        do {
            if fm.fileExists(atPath: activeURL.path) { try fm.removeItem(at: activeURL) }
            try fm.moveItem(at: tempURL, to: activeURL)
            let info = ["version": manifest.version, "sha256": manifest.sha256 ?? "", "installed_at": ISO8601DateFormatter().string(from: Date())]
            try JSONSerialization.data(withJSONObject: info).write(to: versionURL, options: .atomic)
            installedVersion = manifest.version
        } catch {
            // Restore the backup if the swap failed half-way.
            try? fm.removeItem(at: activeURL)
            if fm.fileExists(atPath: backupURL.path) {
                try? fm.copyItem(at: backupURL, to: activeURL)
            }
            try? fm.removeItem(at: tempURL)
            throw PatchUpdateError.installFailed
        }
    }

    /// Never show a crash for a failed update: keep the old file and report.
    private func fallback(_ error: PatchUpdateError) {
        try? FileManager.default.removeItem(at: tempURL)
        status = .failed(error.errorDescription ?? "patch.error.network")
    }

    /// Restores the previous version if the new one cannot load.
    func rollbackIfNeeded() -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: backupURL.path) else { return false }
        try? fm.removeItem(at: activeURL)
        guard (try? fm.copyItem(at: backupURL, to: activeURL)) != nil else { return false }
        try? fm.removeItem(at: versionURL)
        installedVersion = Self.readInstalledVersion()
        return true
    }

    /// URL of the active patch file, if any.
    var activePatchURL: URL? {
        FileManager.default.fileExists(atPath: activeURL.path) ? activeURL : nil
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }
}
