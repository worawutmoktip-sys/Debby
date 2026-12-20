import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Key bundle (.3105key)
//
// A key bundle is a signed JSON document:
//
//   {
//     "key": "3105-ABCD-EFGH-JKLM",
//     "edition": "standard",
//     "expires": "2027-12-31",     // optional, yyyy-MM-dd
//     "note": "customer name",     // optional, free text
//     "signature": "base64(Ed25519(payload))"
//   }
//
// The payload that gets signed is the same JSON without "signature",
// keys sorted, no whitespace. Only bundles signed by the private key
// that matches ActivationKeyVerifier.publicKeyBase64 are accepted.

struct ActivationKeyBundle: Codable, Equatable {
    var key: String
    var edition: String?
    var expires: String?
    var note: String?
    /// Patch package this key unlocks (optional).
    var patchID: String?
    /// Human readable name of that patch.
    var patchName: String?
    var signature: String?

    var expiryDate: Date? {
        guard let expires, !expires.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: expires)
    }

    var isExpired: Bool {
        guard let expiryDate else { return false }
        return expiryDate < Calendar.current.startOfDay(for: Date())
    }
}

enum ActivationError: LocalizedError {
    case unreadable
    case notABundle
    case notBundleKey
    case invalidSignature
    case expired
    case wrongPatch
    case storage

    var errorDescription: String? {
        switch self {
        case .unreadable: return "activation.error.unreadable"
        case .notABundle: return "activation.error.not_bundle"
        case .notBundleKey: return "activation.error.not_bundle_key"
        case .invalidSignature: return "activation.error.signature"
        case .expired: return "activation.error.expired"
        case .wrongPatch: return "activation.error.wrong_patch"
        case .storage: return "activation.error.storage"
        }
    }
}

// MARK: - Verification

enum ActivationKeyVerifier {
    /// Ed25519 public key (raw, 32 bytes, base64).
    /// Replace with `KEYGEN_PUBLIC_KEY` printed by tools/keygen.cpp.
    static let publicKeyBase64 = "KNSVn9onzNn8rKGMrvSPRLjVbe9KfMOYkRxVlXepdZY="

    static var publicKey: Curve25519.Signing.PublicKey? {
        guard let data = Data(base64Encoded: publicKeyBase64),
              data.count == 32,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: data) else {
            return nil
        }
        return key
    }

    /// Canonical bytes that the signature covers.
    static func signedPayload(of bundle: ActivationKeyBundle) -> Data {
        var fields: [(String, String)] = [("key", bundle.key)]
        if let edition = bundle.edition { fields.append(("edition", edition)) }
        if let expires = bundle.expires { fields.append(("expires", expires)) }
        if let note = bundle.note { fields.append(("note", note)) }
        if let patchID = bundle.patchID { fields.append(("patchID", patchID)) }
        if let patchName = bundle.patchName { fields.append(("patchName", patchName)) }
        fields.sort { $0.0 < $1.0 }

        var json = "{"
        for (index, field) in fields.enumerated() {
            if index > 0 { json += "," }
            json += "\"\(field.0)\":\(quoted(field.1))"
        }
        json += "}"
        return Data(json.utf8)
    }

    private static func quoted(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    static func parse(_ data: Data, expectedPatchID: String? = nil) throws -> ActivationKeyBundle {
        guard let bundle = try? JSONDecoder().decode(ActivationKeyBundle.self, from: data) else {
            throw ActivationError.notABundle
        }
        guard !bundle.key.isEmpty, let signature = bundle.signature,
              let signatureData = Data(base64Encoded: signature) else {
            throw ActivationError.notABundle
        }
        guard let publicKey,
              publicKey.isValidSignature(signatureData, for: signedPayload(of: bundle)) else {
            throw ActivationError.invalidSignature
        }
        guard !bundle.isExpired else { throw ActivationError.expired }
        if let bound = bundle.patchID, let expected = expectedPatchID, bound != expected {
            throw ActivationError.wrongPatch
        }
        return bundle
    }
}

// MARK: - Patch package inspection

/// Reads just enough of a `.3105pass` patch package to know which patch a key
/// belongs to. The package starts with the magic "3105PATCH\0" followed by a
/// binary property list envelope.
enum PatchPackageInspector {
    private static let magic = Data("3105PATCH\0".utf8)

    struct Summary: Equatable {
        let packageID: String
        let schemaVersion: Int
        let isPasswordProtected: Bool
    }

    static func inspect(_ data: Data) throws -> Summary {
        guard data.count > magic.count, data.prefix(magic.count) == magic else {
            throw ActivationError.notABundle
        }
        let body = Data(data.dropFirst(magic.count))
        guard let plist = try? PropertyListSerialization.propertyList(
            from: body,
            options: [],
            format: nil
        ) as? [String: Any],
              let packageID = plist["packageID"] as? String
        else {
            throw ActivationError.notABundle
        }
        return Summary(
            packageID: packageID,
            schemaVersion: plist["schemaVersion"] as? Int ?? 0,
            isPasswordProtected: plist["isPasswordProtected"] as? Bool ?? false
        )
    }
}

// MARK: - Storage

enum ActivationStore {
    static let bundleStorageKey = "activation.bundle"
    static let isUnlockedKey = "activation.unlocked"

    static var unlockedBundle: ActivationKeyBundle? {
        guard let data = UserDefaults.standard.data(forKey: bundleStorageKey),
              let bundle = try? JSONDecoder().decode(ActivationKeyBundle.self, from: data) else {
            return nil
        }
        return bundle
    }

    static var isUnlocked: Bool {
        guard UserDefaults.standard.bool(forKey: isUnlockedKey),
              let bundle = unlockedBundle else { return false }
        return !bundle.isExpired
    }

    static func save(_ bundle: ActivationKeyBundle) {
        if let data = try? JSONEncoder().encode(bundle) {
            UserDefaults.standard.set(data, forKey: bundleStorageKey)
        }
        UserDefaults.standard.set(true, forKey: isUnlockedKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: bundleStorageKey)
        UserDefaults.standard.set(false, forKey: isUnlockedKey)
    }
}

// MARK: - Activation page

struct ActivationView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keyText = ""
    @State private var errorMessage: String?
    @State private var success = false
    @State private var showImporter = false
    @State private var info: ActivationKeyBundle?
    @State private var patchSummary: PatchPackageInspector.Summary?
    @State private var showPackageImporter = false

    var onUnlocked: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header

                    VStack(spacing: 12) {
                        TextField(language.text("activation.placeholder"), text: $keyText, axis: .vertical)
                            .lineLimit(1...6)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                            .padding(12)
                            .background(
                                Color(uiColor: .secondarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .onSubmit(activateTypedKey)

                        Button(action: activateTypedKey) {
                            Text(language.text("activation.activate"))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button {
                            showImporter = true
                        } label: {
                            Label(language.text("activation.import_bundle"), systemImage: "doc.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        Button {
                            showPackageImporter = true
                        } label: {
                            Label(language.text("activation.import_package"), systemImage: "shippingbox")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    .padding(.horizontal, AppTheme.pageInset)

                    if let patchSummary {
                        Label(
                            language.text("activation.patch_detected", patchSummary.packageID),
                            systemImage: "shippingbox.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, AppTheme.pageInset + 4)
                    }

                    if let errorMessage {
                        Label(language.text(errorMessage), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, AppTheme.pageInset + 4)
                    }

                    if let info {
                        bundleInfo(info)
                    }

                    footer
                }
                .padding(.vertical, 28)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(language.text("activation.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AppLogo(size: 28)
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.data, UTType(filenameExtension: "3105key") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { importBundle(from: url) }
                case .failure:
                    errorMessage = ActivationError.unreadable.errorDescription
                }
            }
            .fileImporter(
                isPresented: $showPackageImporter,
                allowedContentTypes: [.data, UTType(filenameExtension: "3105pass") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { importPatchPackage(from: url) }
                case .failure:
                    errorMessage = ActivationError.unreadable.errorDescription
                }
            }
            .onChange(of: success) { unlocked in
                guard unlocked else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.05 : 0.6)) {
                    onUnlocked()
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            AppLogo(size: 64)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("3105")
                .font(.title2.weight(.semibold))
            Text(language.text("activation.subtitle"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func bundleInfo(_ bundle: ActivationKeyBundle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(language.text("activation.valid"), systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .font(.footnote.weight(.semibold))
            Text(bundle.key)
                .font(.system(.footnote, design: .monospaced))
            if let edition = bundle.edition, !edition.isEmpty {
                Text(language.text("activation.edition", edition))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let note = bundle.note, !note.isEmpty {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let expires = bundle.expires, !expires.isEmpty {
                Text(language.text("activation.expires", expires))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let patchName = bundle.patchName, !patchName.isEmpty {
                Text(language.text("activation.patch_for", patchName))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .padding(.horizontal, AppTheme.pageInset)
    }

    private var footer: some View {
        Text(language.text("activation.footer"))
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
    }

    private func activateTypedKey() {
        let typed = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        success = false
        info = nil
        guard typed.hasPrefix("{"), let data = typed.data(using: .utf8) else {
            errorMessage = ActivationError.notBundleKey.errorDescription
            return
        }
        do {
            let bundle = try ActivationKeyVerifier.parse(data, expectedPatchID: patchSummary?.packageID)
            info = bundle
            errorMessage = nil
            keyText = bundle.key
            ActivationStore.save(bundle)
            success = true
        } catch let error as ActivationError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = ActivationError.unreadable.errorDescription
        }
    }

    private func importBundle(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let bundle = try ActivationKeyVerifier.parse(data, expectedPatchID: patchSummary?.packageID)
            info = bundle
            errorMessage = nil
            keyText = bundle.key
            ActivationStore.save(bundle)
            success = true
        } catch let error as ActivationError {
            errorMessage = error.errorDescription
            info = nil
        } catch {
            errorMessage = ActivationError.unreadable.errorDescription
            info = nil
        }
    }

    private func importPatchPackage(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            patchSummary = try PatchPackageInspector.inspect(data)
            errorMessage = nil
        } catch {
            patchSummary = nil
            errorMessage = ActivationError.notABundle.errorDescription
        }
    }
}
