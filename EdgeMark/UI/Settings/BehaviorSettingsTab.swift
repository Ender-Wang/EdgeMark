import SwiftUI

struct BehaviorSettingsTab: View {
    @Environment(AppSettings.self) var appSettings
    @Environment(L10n.self) var l10n

    @State private var edgeSide: EdgeSide
    @State private var dismissalMode: DismissalMode
    @State private var edgeActivationEnabled: Bool
    @State private var activationDelay: Double
    @State private var toggleDismissDelay: Double
    @State private var excludeCorners: Bool
    @State private var autoHideOnMouseExit: Bool
    @State private var hideDelay: Double
    @State private var hideOnClickOutside: Bool
    @State private var swipeToNavigateEnabled: Bool
    @State private var editorSwipeToNavigateEnabled: Bool
    @State private var swipeGestureSensitivity: Double
    @State private var animationStyle: AnimationStyle

    init() {
        let s = PanelSettings.shared
        _edgeSide = State(initialValue: s.edgeSide)
        _dismissalMode = State(initialValue: s.dismissalMode)
        _edgeActivationEnabled = State(initialValue: s.edgeActivationEnabled)
        _activationDelay = State(initialValue: s.activationDelay)
        _toggleDismissDelay = State(initialValue: s.toggleDismissDelay)
        _excludeCorners = State(initialValue: s.excludeCorners)
        _autoHideOnMouseExit = State(initialValue: s.autoHideOnMouseExit)
        _hideDelay = State(initialValue: s.hideDelay)
        _hideOnClickOutside = State(initialValue: s.hideOnClickOutside)
        _swipeToNavigateEnabled = State(initialValue: s.swipeToNavigateEnabled)
        _editorSwipeToNavigateEnabled = State(initialValue: s.editorSwipeToNavigateEnabled)
        _swipeGestureSensitivity = State(initialValue: s.swipeGestureSensitivity)
        _animationStyle = State(initialValue: s.animationStyle)
    }

    var body: some View {
        @Bindable var appSettings = appSettings

        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(l10n["settings.animation.style"], selection: $animationStyle) {
                        Text(l10n["settings.animation.slide"]).tag(AnimationStyle.slide)
                        Text(l10n["settings.animation.fade"]).tag(AnimationStyle.fade)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .onChange(of: animationStyle) { _, v in
                        PanelSettings.shared.animationStyle = v
                    }

                    Text(l10n["settings.animation.note"])
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label(l10n["settings.animation.section"], systemImage: "sparkles")
            }

            Section {
                Picker(l10n["settings.general.edge"], selection: $edgeSide) {
                    Text(l10n["settings.general.left"]).tag(EdgeSide.left)
                    Text(l10n["settings.general.right"]).tag(EdgeSide.right)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: edgeSide) { _, newValue in
                    PanelSettings.shared.edgeSide = newValue
                }
            } header: {
                Label(l10n["settings.general.panelPosition"], systemImage: "sidebar.right")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(l10n["settings.viewMode.picker"], selection: $appSettings.noteViewMode) {
                        ForEach(AppSettings.NoteViewMode.allCases, id: \.self) { mode in
                            Text(mode.displayName(l10n)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(appSettings.noteViewMode.description(l10n))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label(l10n["settings.viewMode.section"], systemImage: "rectangle.split.2x1")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(l10n["settings.menus.openOnHover"], isOn: $appSettings.openMenusOnHover)
                    Text(l10n["settings.menus.hint"])
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label(l10n["settings.menus.section"], systemImage: "menubar.rectangle")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(l10n["settings.gesture.enableSwipe"], isOn: $swipeToNavigateEnabled)
                        .onChange(of: swipeToNavigateEnabled) { _, v in
                            PanelSettings.shared.swipeToNavigateEnabled = v
                        }

                    Text(l10n["settings.desc.swipeBack"])
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(l10n["settings.gesture.enableEditorSwipe"], isOn: $editorSwipeToNavigateEnabled)
                        .onChange(of: editorSwipeToNavigateEnabled) { _, v in
                            PanelSettings.shared.editorSwipeToNavigateEnabled = v
                        }

                    Text(l10n["settings.desc.editorSwipe"])
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if swipeToNavigateEnabled || editorSwipeToNavigateEnabled {
                    HStack {
                        Text(l10n["settings.gesture.sensitivity"])
                        Slider(value: $swipeGestureSensitivity, in: 0 ... 1, step: 0.1)
                            .onChange(of: swipeGestureSensitivity) { _, v in
                                PanelSettings.shared.swipeGestureSensitivity = v
                            }
                        Text(String(format: "%.0f%%", swipeGestureSensitivity * 100))
                            .monospacedDigit()
                            .lineLimit(1)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            } header: {
                Label(l10n["settings.gesture.swipeNavigation"], systemImage: "hand.draw")
            }

            Section {
                Toggle(l10n["settings.general.enableEdgeActivation"], isOn: $edgeActivationEnabled)
                    .onChange(of: edgeActivationEnabled) { _, v in
                        PanelSettings.shared.edgeActivationEnabled = v
                    }

                if edgeActivationEnabled {
                    HStack {
                        Text(l10n["settings.general.activationDelay"])
                        Slider(value: $activationDelay, in: 0 ... 1, step: 0.1)
                            .onChange(of: activationDelay) { _, v in
                                PanelSettings.shared.activationDelay = v
                            }
                        Text(String(format: "%.1fs", activationDelay))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }

                    Toggle(l10n["settings.general.excludeCorners"], isOn: $excludeCorners)
                        .onChange(of: excludeCorners) { _, v in
                            PanelSettings.shared.excludeCorners = v
                        }
                }
            } header: {
                Label(l10n["settings.general.edgeActivation"], systemImage: "cursorarrow.motionlines")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(l10n["settings.dismissal.mode"], selection: $dismissalMode) {
                        Text(l10n["settings.dismissal.auto"]).tag(DismissalMode.auto)
                        Text(l10n["settings.dismissal.toggle"]).tag(DismissalMode.toggle)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .onChange(of: dismissalMode) { _, v in
                        PanelSettings.shared.dismissalMode = v
                    }

                    if dismissalMode == .toggle {
                        Text(l10n["settings.dismissal.toggleHint"])
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if dismissalMode == .auto {
                    Toggle(l10n["settings.general.autoHideOnExit"], isOn: $autoHideOnMouseExit)
                        .onChange(of: autoHideOnMouseExit) { _, v in
                            PanelSettings.shared.autoHideOnMouseExit = v
                        }

                    if autoHideOnMouseExit {
                        HStack {
                            Text(l10n["settings.general.hideDelay"])
                            Slider(value: $hideDelay, in: 0 ... 3, step: 0.1)
                                .onChange(of: hideDelay) { _, v in
                                    PanelSettings.shared.hideDelay = v
                                }
                            Text(String(format: "%.1fs", hideDelay))
                                .monospacedDigit()
                                .frame(width: 36, alignment: .trailing)
                        }
                    }

                    Toggle(l10n["settings.general.hideOnClickOutside"], isOn: $hideOnClickOutside)
                        .onChange(of: hideOnClickOutside) { _, v in
                            PanelSettings.shared.hideOnClickOutside = v
                        }
                } else {
                    HStack {
                        Text(l10n["settings.dismissal.toggleDelay"])
                        Slider(value: $toggleDismissDelay, in: 0.05 ... 2.0, step: 0.05)
                            .onChange(of: toggleDismissDelay) { _, v in
                                PanelSettings.shared.toggleDismissDelay = v
                            }
                        Text(String(format: "%.2fs", toggleDismissDelay))
                            .monospacedDigit()
                            .frame(width: 42, alignment: .trailing)
                    }
                }
            } header: {
                Label(l10n["settings.dismissal.section"], systemImage: "eye.slash")
            }
        }
        .formStyle(.grouped)
        .animation(.easeInOut(duration: 0.2), value: dismissalMode)
        .animation(.easeInOut(duration: 0.2), value: edgeActivationEnabled)
        .animation(.easeInOut(duration: 0.2), value: autoHideOnMouseExit)
        .animation(.easeInOut(duration: 0.2), value: swipeToNavigateEnabled)
        .animation(.easeInOut(duration: 0.2), value: editorSwipeToNavigateEnabled)
        .animation(.easeInOut(duration: 0.2), value: appSettings.noteViewMode)
    }
}
