import SwiftUI

/// Server-backed license gate shown before the main UI.
struct LicenseActivationView: View {
    @Environment(\.appLanguage) private var language
    @ObservedObject var manager: LicenseManager
    @State private var keyText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        AppLogo(size: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text("3105")
                            .font(.title2.weight(.semibold))
                        Text(language.text("license.subtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }

                    VStack(spacing: 12) {
                        TextField(language.text("license.placeholder"), text: $keyText)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                            .padding(12)
                            .background(
                                Color(uiColor: .secondarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .onSubmit(activate)

                        Button(action: activate) {
                            if manager.isBusy {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text(language.text("license.activate"))
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(manager.isBusy || keyText.trimmingCharacters(in: .whitespaces).isEmpty)

                        if let error = manager.errorMessage {
                            Label(language.text(error), systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, AppTheme.pageInset)

                    Text(language.text("license.footer"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .padding(.vertical, 28)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(language.text("license.title"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func activate() {
        let key = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        Task { await manager.activate(key: key) }
    }
}
