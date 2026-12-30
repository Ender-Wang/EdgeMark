import SwiftUI

/// One menu can be active in the panel, including when both columns show More buttons.
@Observable
final class ActionMenuState {
    enum Phase {
        case closed, waitingToOpen, hovered, waitingToClose, clicked

        var isPresented: Bool {
            self == .hovered || self == .waitingToClose || self == .clicked
        }
    }

    private var activeID: UUID?
    private var phase = Phase.closed

    func phase(for id: UUID) -> Phase {
        activeID == id ? phase : .closed
    }

    func click(_ id: UUID) {
        if phase(for: id) == .clicked {
            dismiss()
        } else {
            activeID = id
            phase = .clicked
        }
    }

    func hover(_ id: UUID, inside: Bool, enabled: Bool) {
        guard phase != .clicked else { return }
        if !enabled {
            dismiss(id)
        } else if inside {
            phase = phase(for: id).isPresented ? .hovered : .waitingToOpen
            activeID = id
        } else if activeID == id {
            if phase.isPresented {
                phase = .waitingToClose
            } else {
                dismiss()
            }
        }
    }

    func finishDelay(for id: UUID, from expected: Phase) {
        guard phase(for: id) == expected else { return }
        switch expected {
        case .waitingToOpen: phase = .hovered
        case .waitingToClose: dismiss()
        default: break
        }
    }

    /// Ignore late dismissals from a popover that has already been replaced.
    @discardableResult
    func dismiss(_ id: UUID? = nil) -> Bool {
        guard id == nil || activeID == id else { return false }
        let wasPresented = phase.isPresented
        activeID = nil
        phase = .closed
        return wasPresented
    }
}

/// A compact overflow control that reveals header actions on hover and click.
/// The popover preserves the header's layout, so titles never move as actions appear.
struct HeaderActionMenu<MenuContent: View>: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ActionMenuState.self) private var menus
    @State private var menuID = UUID()

    let systemName: String
    let help: String
    let arrowEdge: Edge
    private let menuContent: (@escaping () -> Void) -> MenuContent

    init(
        systemName: String = "ellipsis",
        help: String,
        arrowEdge: Edge = .top,
        @ViewBuilder content: @escaping (@escaping () -> Void) -> MenuContent,
    ) {
        self.systemName = systemName
        self.help = help
        self.arrowEdge = arrowEdge
        menuContent = content
    }

    var body: some View {
        let phase = menus.phase(for: menuID)
        AdaptiveIconButton(
            systemName: systemName,
            help: help,
            isActive: phase.isPresented,
        ) {
            menus.click(menuID)
        }
        .onHover(perform: updateHover)
        .popover(
            isPresented: Binding(
                get: { menus.phase(for: menuID).isPresented },
                set: { if !$0 { dismiss() } },
            ),
            attachmentAnchor: .rect(.bounds),
            arrowEdge: arrowEdge,
        ) {
            menuContent(dismiss)
                .padding(6)
                .frame(minWidth: 190)
                .onHover { inside in
                    if menus.phase(for: menuID).isPresented { updateHover(inside) }
                }
        }
        .task(id: phase) {
            switch phase {
            case .waitingToOpen: try? await Task.sleep(for: .milliseconds(120))
            case .waitingToClose: try? await Task.sleep(for: .milliseconds(280))
            default: return
            }
            guard !Task.isCancelled else { return }
            menus.finishDelay(for: menuID, from: phase)
        }
        .onChange(of: settings.openMenusOnHover) { _, enabled in
            if !enabled { updateHover(false) }
        }
        .onDisappear(perform: dismiss)
    }

    private func updateHover(_ inside: Bool) {
        menus.hover(menuID, inside: inside, enabled: settings.openMenusOnHover)
    }

    private func dismiss() {
        menus.dismiss(menuID)
    }
}

/// A full-width action row used inside `HeaderActionMenu` popovers.
struct HeaderActionButton: View {
    let title: String
    let systemName: String
    var role: ButtonRole?
    var isSelected = false
    let action: () -> Void

    var body: some View {
        ActionMenuRow(role: role, action: action) {
            Image(systemName: systemName)
                .frame(width: 18)
            Text(title)
            Spacer(minLength: 16)
            if isSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
            }
        }
    }
}

struct ActionMenuRow<Label: View>: View {
    @Environment(AppSettings.self) private var appSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var role: ButtonRole?
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var isHovered = false

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: 8) {
                label()
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                hoverBackground
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        if role == .destructive, isHovered {
            return .red
        }
        return isHovered ? .primary : .secondary
    }

    @ViewBuilder
    private var hoverBackground: some View {
        if #available(macOS 26.0, *), appSettings.usesLiquidGlass, isHovered {
            let shape = RoundedRectangle(
                cornerRadius: SurfaceMetrics.liquidGlassControlCornerRadius,
                style: .continuous,
            )
            shape
                .fill(.primary.opacity(0.12))
                .overlay {
                    shape.stroke(.primary.opacity(0.08), lineWidth: 0.5)
                }
        } else {
            RoundedRectangle(
                cornerRadius: SurfaceMetrics.classicControlCornerRadius,
                style: .continuous,
            )
            .fill(.primary.opacity(isHovered ? 0.1 : 0))
        }
    }
}
