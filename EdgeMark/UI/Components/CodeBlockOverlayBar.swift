import MarkdownEngine
import SwiftUI

struct CodeBlockOverlayBar: View {
    let selection: CodeBlockSelection
    let onSelectLanguage: (Int, String) -> Void
    let onCopy: (String) -> Void

    @State private var didCopy = false
    @State private var copyResetTask: Task<Void, Never>?

    private var activeLanguageID: String {
        (selection.language ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    var body: some View {
        let l10n = L10n.shared
        HStack(spacing: 4) {
            Menu {
                ForEach(CodeBlockLanguageHelper.commonLanguages) { option in
                    Button {
                        onSelectLanguage(selection.id, option.id)
                    } label: {
                        if option.id == activeLanguageID {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(CodeBlockLanguageHelper.displayName(for: selection.language))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(l10n["editor.codeBlock.changeLanguage"])

            Divider()
                .frame(height: 12)

            Button {
                onCopy(selection.code)
                copyResetTask?.cancel()
                didCopy = true
                copyResetTask = Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    guard !Task.isCancelled else { return }
                    didCopy = false
                }
            } label: {
                Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(didCopy ? Color.green : Color.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(didCopy ? l10n["editor.codeBlock.copied"] : l10n["editor.codeBlock.copy"])
            .accessibilityLabel(didCopy ? l10n["editor.codeBlock.copied"] : l10n["editor.codeBlock.copy"])
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        }
        .onDisappear {
            copyResetTask?.cancel()
        }
    }
}
