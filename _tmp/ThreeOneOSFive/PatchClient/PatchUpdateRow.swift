import SwiftUI

/// Small "Check for patch update" row for Settings.
struct PatchUpdateRow: View {
    @StateObject private var updater = PatchUpdater.shared
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(language.text("patch.status"), systemImage: "arrow.triangle.2.circlepath")
                Spacer()
                Text(statusText)
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            }
            Button {
                Task { await updater.checkForUpdate() }
            } label: {
                Text(language.text("patch.check_now"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
        }
        .padding(.vertical, 2)
    }

    private var isBusy: Bool {
        switch updater.status {
        case .checking, .downloading: return true
        default: return false
        }
    }

    private var statusText: String {
        switch updater.status {
        case .idle: return updater.installedVersion ?? "—"
        case .checking: return language.text("patch.checking")
        case .upToDate(let version): return language.text("patch.up_to_date", version)
        case .downloading(let version): return language.text("patch.downloading", version)
        case .updated(let version): return language.text("patch.updated", version)
        case .failed(let key): return language.text(key)
        }
    }
}
