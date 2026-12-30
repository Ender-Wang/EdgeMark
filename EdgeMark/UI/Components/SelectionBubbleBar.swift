import AppKit
import SwiftUI

struct SelectionBubbleBar: View {
    enum Action: Equatable, Sendable {
        case copy
        case heading(Int)
        case taskList
        case blockquote
        case bold
        case italic
        case highlight
        case strikethrough
        case inlineCode
        case link
        case codeBlock
        case clearFormatting
    }

    @Environment(AppSettings.self) private var appSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let state: SelectionBubbleState
    let onAction: (Action) -> Void

    @State private var didCopy = false
    @State private var copyResetTask: Task<Void, Never>?
    @State private var hoveredItemID: String?
    @State private var visibleTooltipID: String?
    @State private var buttonMidX: [String: CGFloat] = [:]
    @State private var barSize: CGSize = .zero
    @State private var tooltipWidth: CGFloat = 0
    @State private var showTooltipTask: Task<Void, Never>?
    @State private var hideTooltipTask: Task<Void, Never>?

    var body: some View {
        let l10n = L10n.shared
        let formatting = state.formatting
        let barContent = HStack(spacing: 2) {
            BubbleActionButton(
                systemName: didCopy ? "checkmark" : "doc.on.doc",
                accessibilityLabel: didCopy ? l10n["editor.format.copied"] : l10n["editor.format.copy"],
                isActive: false,
                tintOverride: didCopy ? .green : nil,
                onMidXChanged: { updateButtonMidX(id: "copy", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "copy", isHovering: $0) },
            ) {
                onAction(.copy)
                copyResetTask?.cancel()
                didCopy = true
                copyResetTask = Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    guard !Task.isCancelled else { return }
                    didCopy = false
                }
            }

            HeadingMenuButton(
                headingLevel: formatting.headingLevel,
                accessibilityLabel: l10n["editor.format.heading"],
                bodyTitle: l10n.t("editor.format.unavailable", l10n["editor.format.body"]),
                h1Title: l10n["editor.format.heading1"],
                h2Title: l10n["editor.format.heading2"],
                h3Title: l10n["editor.format.heading3"],
                onMidXChanged: { updateButtonMidX(id: "heading", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "heading", isHovering: $0) },
            ) { level in
                onAction(.heading(level))
            }

            BubbleActionButton(
                systemName: "checklist",
                accessibilityLabel: l10n.t("editor.format.unavailable", l10n["editor.format.taskList"]),
                isActive: false,
                isEnabled: false,
                onMidXChanged: { updateButtonMidX(id: "taskList", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "taskList", isHovering: $0) },
            ) {}

            BubbleActionButton(
                systemName: "text.quote",
                accessibilityLabel: l10n["editor.format.blockquote"],
                isActive: formatting.isBlockquote,
                onMidXChanged: { updateButtonMidX(id: "blockquote", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "blockquote", isHovering: $0) },
            ) {
                onAction(.blockquote)
            }

            bubbleDivider

            BubbleActionButton(
                systemName: "bold",
                accessibilityLabel: l10n["editor.format.bold"],
                isActive: formatting.isBold,
                onMidXChanged: { updateButtonMidX(id: "bold", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "bold", isHovering: $0) },
            ) {
                onAction(.bold)
            }

            BubbleActionButton(
                systemName: "italic",
                accessibilityLabel: l10n["editor.format.italic"],
                isActive: formatting.isItalic,
                onMidXChanged: { updateButtonMidX(id: "italic", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "italic", isHovering: $0) },
            ) {
                onAction(.italic)
            }

            BubbleActionButton(
                systemName: "highlighter",
                accessibilityLabel: l10n["editor.format.highlight"],
                isActive: formatting.isHighlight,
                onMidXChanged: { updateButtonMidX(id: "highlight", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "highlight", isHovering: $0) },
            ) {
                onAction(.highlight)
            }

            BubbleActionButton(
                systemName: "strikethrough",
                accessibilityLabel: l10n["editor.format.strikethrough"],
                isActive: false,
                onMidXChanged: { updateButtonMidX(id: "strikethrough", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "strikethrough", isHovering: $0) },
            ) {
                onAction(.strikethrough)
            }

            BubbleActionButton(
                systemName: "chevron.left.forwardslash.chevron.right",
                accessibilityLabel: l10n["editor.format.inlineCode"],
                isActive: false,
                onMidXChanged: { updateButtonMidX(id: "inlineCode", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "inlineCode", isHovering: $0) },
            ) {
                onAction(.inlineCode)
            }

            BubbleActionButton(
                systemName: "link",
                accessibilityLabel: l10n["editor.format.link"],
                isActive: false,
                onMidXChanged: { updateButtonMidX(id: "link", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "link", isHovering: $0) },
            ) {
                onAction(.link)
            }

            bubbleDivider

            BubbleActionButton(
                systemName: "curlybraces.square",
                accessibilityLabel: l10n.t("editor.format.unavailable", l10n["editor.format.codeBlock"]),
                isActive: false,
                isEnabled: false,
                onMidXChanged: { updateButtonMidX(id: "codeBlock", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "codeBlock", isHovering: $0) },
            ) {}

            BubbleActionButton(
                systemName: "eraser",
                accessibilityLabel: l10n.t("editor.format.unavailable", l10n["editor.format.clearFormatting"]),
                isActive: false,
                isEnabled: false,
                onMidXChanged: { updateButtonMidX(id: "clearFormatting", midX: $0) },
                onHoverChanged: { handleButtonHover(id: "clearFormatting", isHovering: $0) },
            ) {}
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .fixedSize()
        .coordinateSpace(name: "SelectionBubbleBar")
        .onGeometryChange(for: CGSize.self) { $0.size } action: { barSize = $0 }
        .focusable(false)
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            dismissTooltipNow()
        }
        .onDisappear {
            copyResetTask?.cancel()
            dismissTooltipNow()
        }

        styledBar(barContent)
            .overlay(alignment: .topLeading) {
                if let id = visibleTooltipID,
                   let title = tooltipTitle(for: id, l10n: l10n),
                   let rawX = buttonMidX[id],
                   barSize.width > 0
                {
                    let clampedX = SelectionBubbleLayout.clampedTooltipX(
                        targetX: rawX,
                        tooltipWidth: tooltipWidth,
                        barWidth: barSize.width,
                    )
                    let showBelow = state.anchorPoint.y < 64
                    let tooltipY = showBelow ? barSize.height + 16 : -16

                    BubbleTooltipPill(text: title)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tooltipWidth = $0 }
                        .position(x: clampedX, y: tooltipY)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: visibleTooltipID)
    }

    @ViewBuilder
    private func styledBar(_ content: some View) -> some View {
        if #available(macOS 26.0, *), appSettings.usesLiquidGlass {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(.primary.opacity(0.14), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
    }

    private func updateButtonMidX(id: String, midX: CGFloat) {
        buttonMidX[id] = midX
    }

    private func dismissTooltipNow() {
        showTooltipTask?.cancel()
        hideTooltipTask?.cancel()
        hoveredItemID = nil
        visibleTooltipID = nil
    }

    private func handleButtonHover(id: String, isHovering: Bool) {
        if isHovering {
            hideTooltipTask?.cancel()
            showTooltipTask?.cancel()
            hoveredItemID = id
            if visibleTooltipID != nil {
                visibleTooltipID = id
            } else {
                showTooltipTask = Task {
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled, hoveredItemID == id else { return }
                    visibleTooltipID = id
                }
            }
        } else if hoveredItemID == id {
            hoveredItemID = nil
            showTooltipTask?.cancel()
            hideTooltipTask?.cancel()
            hideTooltipTask = Task {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, hoveredItemID == nil else { return }
                visibleTooltipID = nil
            }
        }
    }

    private func tooltipTitle(for id: String, l10n: L10n) -> String? {
        switch id {
        case "copy": didCopy ? l10n["editor.format.copied"] : l10n["editor.format.copy"]
        case "heading": l10n["editor.format.heading"]
        case "taskList": l10n.t("editor.format.unavailable", l10n["editor.format.taskList"])
        case "blockquote": l10n["editor.format.blockquote"]
        case "bold": l10n["editor.format.bold"]
        case "italic": l10n["editor.format.italic"]
        case "highlight": l10n["editor.format.highlight"]
        case "strikethrough": l10n["editor.format.strikethrough"]
        case "inlineCode": l10n["editor.format.inlineCode"]
        case "link": l10n["editor.format.link"]
        case "codeBlock": l10n.t("editor.format.unavailable", l10n["editor.format.codeBlock"])
        case "clearFormatting": l10n.t("editor.format.unavailable", l10n["editor.format.clearFormatting"])
        default: nil
        }
    }

    private var bubbleDivider: some View {
        Divider()
            .frame(height: 16)
            .padding(.horizontal, 3)
    }
}

private struct BubbleTooltipPill: View {
    @Environment(AppSettings.self) private var appSettings

    let text: String

    var body: some View {
        let label = Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

        if #available(macOS 26.0, *), appSettings.usesLiquidGlass {
            label
                .glassEffect(.regular, in: Capsule())
        } else {
            label
                .background(.regularMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(.primary.opacity(0.14), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
        }
    }
}

private struct HeadingMenuButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let headingLevel: Int
    let accessibilityLabel: String
    let bodyTitle: String
    let h1Title: String
    let h2Title: String
    let h3Title: String
    let onMidXChanged: (CGFloat) -> Void
    let onHoverChanged: (Bool) -> Void
    let onSelect: (Int) -> Void

    @State private var isHovered = false

    private var isActive: Bool {
        headingLevel > 0
    }

    var body: some View {
        Menu {
            Button {} label: {
                Text(bodyTitle)
            }
            .disabled(true)
            Divider()
            headingMenuItem(level: 1, title: h1Title)
            headingMenuItem(level: 2, title: h2Title)
            headingMenuItem(level: 3, title: h3Title)
        } label: {
            Group {
                if isActive {
                    Text("H\(headingLevel)")
                        .font(.system(size: 11.5, weight: .semibold))
                } else {
                    Image(systemName: "textformat")
                        .font(.system(size: 13.5, weight: .medium))
                }
            }
            .foregroundStyle(isActive ? Color.accentColor : (isHovered ? .primary : .secondary))
            .frame(
                width: SurfaceMetrics.compactControlSize,
                height: SurfaceMetrics.compactControlSize,
            )
            .background(backgroundShape)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focusable(false)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .named("SelectionBubbleBar")).midX
        } action: { midX in
            onMidXChanged(midX)
        }
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
            onHoverChanged(hovering)
        }
        .accessibilityLabel(accessibilityLabel)
    }

    private func headingMenuItem(level: Int, title: String) -> some View {
        Button {
            onSelect(level)
        } label: {
            if headingLevel == level {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    @ViewBuilder
    private var backgroundShape: some View {
        if isActive {
            Capsule()
                .fill(Color.accentColor.opacity(0.16))
        } else if isHovered {
            Capsule()
                .fill(.primary.opacity(0.10))
        }
    }
}

private struct BubbleActionButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let systemName: String
    let accessibilityLabel: String
    let isActive: Bool
    var isEnabled = true
    var tintOverride: Color?
    let onMidXChanged: (CGFloat) -> Void
    let onHoverChanged: (Bool) -> Void
    let action: () -> Void

    @State private var isHovered = false

    private var foregroundColor: Color {
        if !isEnabled {
            return .primary.opacity(0.28)
        }
        return tintOverride ?? (isActive ? Color.accentColor : (isHovered ? .primary : .secondary))
    }

    var body: some View {
        Button {
            if isEnabled {
                action()
            }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(foregroundColor)
                .frame(
                    width: SurfaceMetrics.compactControlSize,
                    height: SurfaceMetrics.compactControlSize,
                )
                .background(backgroundShape)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .named("SelectionBubbleBar")).midX
        } action: { midX in
            onMidXChanged(midX)
        }
        .onHover { hovering in
            if isEnabled {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                    isHovered = hovering
                }
            }
            onHoverChanged(hovering)
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isEnabled ? [] : .isStaticText)
    }

    @ViewBuilder
    private var backgroundShape: some View {
        if isActive, isEnabled {
            Capsule()
                .fill(Color.accentColor.opacity(0.16))
        } else if isHovered, isEnabled {
            Capsule()
                .fill(.primary.opacity(0.10))
        }
    }
}
