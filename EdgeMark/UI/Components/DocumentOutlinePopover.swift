import SwiftUI

struct DocumentOutlinePopover: View {
    let headings: [MarkdownHeadingItem]
    let activeHeadingID: String?
    let title: String
    let emptyMessage: String
    let onSelect: (MarkdownHeadingItem) -> Void
    let onDismiss: () -> Void

    init(
        headings: [MarkdownHeadingItem],
        activeHeadingID: String? = nil,
        title: String = "Outline",
        emptyMessage: String = "No headings",
        onSelect: @escaping (MarkdownHeadingItem) -> Void,
        onDismiss: @escaping () -> Void,
    ) {
        self.headings = headings
        self.activeHeadingID = activeHeadingID
        self.title = title
        self.emptyMessage = emptyMessage
        self.onSelect = onSelect
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(width: 240)
        .frame(maxHeight: 340)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: SurfaceMetrics.panelCornerRadius, style: .continuous),
        )
        .overlay(
            RoundedRectangle(cornerRadius: SurfaceMetrics.panelCornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5),
        )
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer()

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusable(false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var content: some View {
        if headings.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 20))
                    .foregroundStyle(.tertiary)
                Text(emptyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 28)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(headings) { heading in
                            OutlineHeadingRow(
                                heading: heading,
                                isActive: heading.id == activeHeadingID,
                            ) {
                                onSelect(heading)
                            }
                            .id(heading.id)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 296)
                .onAppear {
                    if let activeHeadingID {
                        proxy.scrollTo(activeHeadingID, anchor: .center)
                    }
                }
            }
        }
    }
}

private struct OutlineHeadingRow: View {
    let heading: MarkdownHeadingItem
    let isActive: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("H\(heading.level)")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isActive ? Color.accentColor : .secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isActive ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06)),
                    )

                Text(heading.title)
                    .font(.system(size: 12.5, weight: headingWeight))
                    .foregroundStyle(isActive ? Color.accentColor : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.leading, CGFloat(heading.level - 1) * 12 + 8)
            .padding(.trailing, 8)
            .padding(.vertical, 5)
            .background(rowBackground)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var headingWeight: Font.Weight {
        if isActive {
            return .semibold
        }
        switch heading.level {
        case 1: return .semibold
        case 2: return .medium
        default: return .regular
        }
    }

    @ViewBuilder
    private var rowBackground: some View {
        if isActive {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
        } else if isHovered {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        }
    }
}
