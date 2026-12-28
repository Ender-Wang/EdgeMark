import AppKit
import Carbon
import MarkdownEngine
import MarkdownEngineCodeBlocks
import MarkdownEngineLatex
import SwiftUI

// MARK: - Image provider

/// Loads EdgeMark asset-dir images for the `![[.STEM/IMG-uuid.ext]]` embed syntax
/// used by the editor's display layer. The on-disk format stays as standard
/// `![](path)` markdown; MarkdownEditorView converts between the two transparently.
struct EdgeMarkImageProvider: EmbeddedImageProvider {
    let noteFolder: String

    func image(for request: EmbeddedImageRequest) -> NSImage? {
        // request.name is the relative path, e.g. ".My-Note/IMG-uuid.png"
        var base = FileStorage.rootURL
        if !noteFolder.isEmpty {
            base = base.appendingPathComponent(noteFolder, isDirectory: true)
        }
        return NSImage(contentsOf: base.appendingPathComponent(request.name))
    }

    func fingerprint() -> AnyHashable {
        noteFolder
    }
}

// MARK: - MarkdownEditorView

/// SwiftUI wrapper around NativeTextViewWrapper (swift-markdown-engine).
/// Manages full-document editing, save debouncing, font observation, and the
/// slash-command popup.
struct MarkdownEditorView: View {
    private struct EditorRebuildIdentity: Hashable {
        let taskCheckboxPreset: String
        let spellChecking: Bool
        let grammarChecking: Bool
        let spellingCorrection: Bool
        let quoteSubstitution: Bool
    }

    let noteID: UUID
    let noteTitle: String
    let noteFolder: String
    let initialContent: String
    let topOverlayInset: CGFloat
    let onContentChanged: (UUID, String) -> Void
    /// Set to new full note content to reload the editor (e.g. from file watcher).
    /// Cleared automatically after the view applies it.
    @Binding var pendingReload: String?
    /// When true, the find bar overlay is visible. Driven by EditorScreen via ⌘F routing.
    var showFindBar: Binding<Bool> = .constant(false)
    /// When true, the document outline popover is visible. Driven by EditorScreen and ⇧⌘C.
    var showOutline: Binding<Bool> = .constant(false)
    var onNavigateNext: (() -> Void)?
    var onNavigatePrevious: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var text: String
    @State private var saveDebouncer = Debouncer(delay: 1.0)
    @State private var outlineDebouncer = Debouncer(delay: 0.15)
    @State private var slashHandler = SlashCommandHandler()
    @State private var noteNavMonitor: Any?
    @State private var selectionObserver: NSObjectProtocol?
    @State private var headings: [MarkdownHeadingItem] = []
    @State private var activeCursorLocation = 0
    @State private var isHoveringOutline = false

    /// Per-note scroll offsets persisted across editor unmount/remount (engine 0.12.0
    /// `onPersistScrollOffset` / `restoreScrollOffset`). Session-level — not persisted
    /// to disk (matches the engine's original coordinator-level offsets). Keyed by noteID.
    private static var scrollOffsets: [String: CGFloat] = [:]
    /// Latched at init — never updated on re-render. Guards against @Observable pushing
    /// a new selectedNote into the animating-out EditorScreen, which would overwrite
    /// onContentChanged's captured note ID while @State text still holds the old note's content.
    @State private var stableNoteID: UUID

    init(
        noteID: UUID,
        noteTitle: String,
        noteFolder: String,
        initialContent: String,
        topOverlayInset: CGFloat = 0,
        onContentChanged: @escaping (UUID, String) -> Void,
        pendingReload: Binding<String?> = .constant(nil),
        showFindBar: Binding<Bool> = .constant(false),
        showOutline: Binding<Bool> = .constant(false),
        onNavigateNext: (() -> Void)? = nil,
        onNavigatePrevious: (() -> Void)? = nil,
    ) {
        self.noteID = noteID
        self.noteTitle = noteTitle
        self.noteFolder = noteFolder
        self.initialContent = initialContent
        self.topOverlayInset = topOverlayInset
        self.onContentChanged = onContentChanged
        _pendingReload = pendingReload
        self.showFindBar = showFindBar
        self.showOutline = showOutline
        self.onNavigateNext = onNavigateNext
        self.onNavigatePrevious = onNavigatePrevious
        let displayText = Self.imagesToEmbeds(initialContent)
        _text = State(initialValue: displayText)
        _stableNoteID = State(initialValue: noteID)
    }

    var body: some View {
        // Reading AppSettings.shared properties here registers @Observable tracking —
        // the view re-renders (and NativeTextViewWrapper.updateNSView re-applies font)
        // whenever editorFontName or editorFontSize changes.
        let appSettings = AppSettings.shared

        var config = MarkdownEditorConfiguration.makeEdgeMarkConfig(
            noteFolder: noteFolder,
            bus: MarkdownEditorBus(
                // Formatting-request channels — posting these drives the engine's
                // didMarkdown* actions (bold/italic/code/link/strikethrough), which in
                // 0.8+ also word-wrap the token under the caret when nothing is selected.
                applyBoldRequest: .editorApplyBold,
                applyItalicRequest: .editorApplyItalic,
                applyStrikethroughRequest: .editorApplyStrikethrough,
                applyInlineCodeRequest: .editorApplyInlineCode,
                applyLinkRequest: .editorApplyLink,
                findScrollToRange: .editorFindScrollToRange,
                findClearHighlights: .editorFindClearHighlights,
            ),
        )
        config.safeAreaInsets.top = topOverlayInset
        config.spellChecking = SpellCheckingPolicy(
            continuousSpellChecking: appSettings.spellCheckingEnabled,
            grammarChecking: appSettings.grammarCheckingEnabled,
            automaticSpellingCorrection: appSettings.automaticSpellingCorrectionEnabled,
            automaticQuoteSubstitution: appSettings.automaticQuoteSubstitutionEnabled,
        )

        return ZStack(alignment: .bottom) {
            NativeTextViewWrapper(
                text: $text,
                configuration: config,
                fontName: appSettings.editorFontFamily,
                fontSize: CGFloat(appSettings.editorFontSize),
                documentId: noteID.uuidString,
                onPasteImage: { [noteID, noteTitle, noteFolder] pasteboard in
                    guard let (data, ext) = Self.imageData(from: pasteboard) else { return nil }
                    let note = Note(id: noteID, filename: "\(noteTitle).md", folder: noteFolder)
                    // Return embed syntax — gets inserted into the display-layer text.
                    // onChange converts it back to standard ![](path) markdown before saving.
                    return (try? FileStorage.saveImage(data: data, ext: ext, forNote: note))?.embedMarkdown
                },
                onTextMutation: { mutation in
                    guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
                          !textView.isFieldEditor
                    else {
                        slashHandler.dismiss()
                        return
                    }
                    slashHandler.textDidMutate(mutation, in: textView)
                },
                onSpellCheckingPolicyChanged: { policy in
                    // Persist context-menu spelling/grammar/autocorrect/quote toggles back to settings
                    // so they survive note switches and app restarts.
                    AppSettings.shared.spellCheckingEnabled = policy.continuousSpellChecking
                    AppSettings.shared.grammarCheckingEnabled = policy.grammarChecking
                    AppSettings.shared.automaticSpellingCorrectionEnabled = policy.automaticSpellingCorrection
                    AppSettings.shared.automaticQuoteSubstitutionEnabled = policy.automaticQuoteSubstitution
                },
                onPersistScrollOffset: { docId, offset in
                    Self.scrollOffsets[docId] = offset
                },
                restoreScrollOffset: { docId in
                    Self.scrollOffsets[docId]
                },
                isCursorExcluded: { _ in
                    isHoveringOutline
                },
            )
            // These configuration values are consulted when the native text view is
            // created but are not synchronized by the engine's updateNSView. Rebuild
            // only when one changes so Settings and AppKit menu toggles apply live.
            .id(EditorRebuildIdentity(
                taskCheckboxPreset: appSettings.taskCheckboxPreset.rawValue,
                spellChecking: appSettings.spellCheckingEnabled,
                grammarChecking: appSettings.grammarCheckingEnabled,
                spellingCorrection: appSettings.automaticSpellingCorrectionEnabled,
                quoteSubstitution: appSettings.automaticQuoteSubstitutionEnabled,
            ))
            .onChange(of: text) { _, newText in
                slashHandler.contentDidSynchronize(newText)
                let noteIDSnapshot = stableNoteID
                saveDebouncer.call { [onContentChanged] in
                    // Convert display-layer ![[path]] embeds back to on-disk ![]( path) before saving.
                    let storage = Self.embedsToImages(newText)
                    onContentChanged(noteIDSnapshot, storage)
                }
                if showOutline.wrappedValue {
                    outlineDebouncer.call {
                        headings = MarkdownOutlineParser.parseHeadings(in: newText)
                    }
                }
            }
            .onChange(of: pendingReload) { _, newContent in
                guard let newContent else { return }
                slashHandler.dismiss()
                saveDebouncer.cancel()
                outlineDebouncer.cancel()
                let displayText = Self.imagesToEmbeds(newContent)
                text = displayText
                if showOutline.wrappedValue {
                    headings = MarkdownOutlineParser.parseHeadings(in: displayText)
                }
                pendingReload = nil
            }
            .onChange(of: showOutline.wrappedValue) { _, isVisible in
                outlineDebouncer.cancel()
                guard isVisible else {
                    isHoveringOutline = false
                    return
                }
                headings = MarkdownOutlineParser.parseHeadings(in: text)
                refreshCursorLocation()
            }
            .overlay(
                ImageDropOverlay { [noteID, noteTitle, noteFolder] url in
                    guard let data = try? Data(contentsOf: url) else { return }
                    let ext = url.pathExtension.lowercased()
                    let note = Note(id: noteID, filename: "\(noteTitle).md", folder: noteFolder)
                    guard let result = try? FileStorage.saveImage(data: data, ext: ext, forNote: note) else { return }
                    // After a drag completes the text view may have lost first responder.
                    // Fall back to walking the window hierarchy to find it.
                    let window = NSApp.keyWindow
                    let tv = (window?.firstResponder as? NSTextView)
                        ?? findEditorTextView(in: window?.contentView)
                    guard let tv else { return }
                    window?.makeFirstResponder(tv)
                    tv.insertText(result.embedMarkdown, replacementRange: tv.selectedRange())
                },
            )

            // Document outline popover — anchored under the top-right header button group.
            .overlay(alignment: .topTrailing) {
                if showOutline.wrappedValue {
                    let l10n = L10n.shared
                    DocumentOutlinePopover(
                        headings: headings,
                        activeHeadingID: MarkdownOutlineParser.activeHeadingID(
                            for: activeCursorLocation,
                            in: headings,
                        ),
                        title: l10n["editor.outline.title"],
                        emptyMessage: l10n["editor.outline.empty"],
                        onSelect: { heading in
                            jumpToHeading(heading)
                        },
                        onDismiss: {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                                showOutline.wrappedValue = false
                            }
                        },
                    )
                    .padding(.top, topOverlayInset + 8)
                    .padding(.trailing, 10)
                    .onHover { isHoveringOutline = $0 }
                    .onDisappear { isHoveringOutline = false }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }

            // Find bar overlay — slides in from the bottom when showFindBar is true.
            if showFindBar.wrappedValue {
                FindBarView(isPresented: showFindBar, editorText: $text)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: showFindBar.wrappedValue)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: showOutline.wrappedValue)
        .onReceive(NotificationCenter.default.publisher(for: .editorRequestFocus)) { notification in
            guard notification.object as? UUID == stableNoteID else { return }
            DispatchQueue.main.async {
                guard let window = NSApp.keyWindow,
                      let textView = findEditorTextView(in: window.contentView)
                else { return }
                window.makeFirstResponder(textView)
            }
        }
        .onAppear {
            if showOutline.wrappedValue {
                headings = MarkdownOutlineParser.parseHeadings(in: text)
                refreshCursorLocation()
            }
            selectionObserver = NotificationCenter.default.addObserver(
                forName: NSTextView.didChangeSelectionNotification,
                object: nil,
                queue: .main,
            ) { notification in
                guard showOutline.wrappedValue,
                      let tv = notification.object as? NSTextView,
                      tv === activeEditorTextView()
                else { return }
                activeCursorLocation = tv.selectedRange().location
            }
            noteNavMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
                guard !ShortcutManager.shared.isRecordingShortcut else { return event }
                // Markdown formatting shortcuts — route through the engine's bus so the
                // didMarkdown* actions run (with word-boundary auto-wrap when no selection).
                // Guard on the editor's text view being focused, not a field editor (find
                // bar / search / rename), so typing into those doesn't bold/italicize.
                if let tv = NSApp.keyWindow?.firstResponder as? NSTextView, !tv.isFieldEditor {
                    let key = event.charactersIgnoringModifiers?.lowercased()
                    let mods = KeyboardShortcut.carbonModifiers(for: event)
                    if key == "b", mods == UInt32(cmdKey) {
                        NotificationCenter.default.post(name: .editorApplyBold, object: nil); return nil
                    }
                    if key == "i", mods == UInt32(cmdKey) {
                        NotificationCenter.default.post(name: .editorApplyItalic, object: nil); return nil
                    }
                    if key == "e", mods == UInt32(cmdKey) {
                        NotificationCenter.default.post(name: .editorApplyInlineCode, object: nil); return nil
                    }
                    if key == "k", mods == UInt32(cmdKey) {
                        NotificationCenter.default.post(name: .editorApplyLink, object: nil); return nil
                    }
                    if key == "x", mods == UInt32(cmdKey | shiftKey) {
                        NotificationCenter.default.post(name: .editorApplyStrikethrough, object: nil); return nil
                    }
                }
                let s = ShortcutSettings.shared
                if s.previousNoteShortcut?.matches(event) == true {
                    onNavigatePrevious?(); return nil
                }
                if s.nextNoteShortcut?.matches(event) == true {
                    onNavigateNext?(); return nil
                }
                return event
            }
        }
        .onDisappear {
            // Flush debounced save immediately on note switch or panel hide.
            // Use stableNoteID (latched @State) — not noteID (let) — because @Observable
            // may re-render this view with a new note's data while it's animating out,
            // which would update onContentChanged to point to the new note. stableNoteID
            // always holds the note that was active when this view was first inserted.
            let capturedID = stableNoteID
            saveDebouncer.cancel()
            outlineDebouncer.cancel()
            let storage = Self.embedsToImages(text)
            onContentChanged(capturedID, storage)
            slashHandler.dismiss()
            if let obs = selectionObserver {
                NotificationCenter.default.removeObserver(obs)
                selectionObserver = nil
            }
            if let m = noteNavMonitor {
                NSEvent.removeMonitor(m); noteNavMonitor = nil
            }
        }
    }

    // MARK: - Document Outline

    private func activeEditorTextView() -> NSTextView? {
        if let panelView = AppDelegate.shared?.panelController?.window?.contentView,
           let textView = findEditorTextView(in: panelView)
        {
            return textView
        }
        if let keyView = NSApp.keyWindow?.contentView {
            return findEditorTextView(in: keyView)
        }
        return nil
    }

    private func refreshCursorLocation() {
        guard let textView = activeEditorTextView() else { return }
        activeCursorLocation = textView.selectedRange().location
    }

    private func jumpToHeading(_ heading: MarkdownHeadingItem) {
        guard let textView = activeEditorTextView(),
              let window = textView.window
        else { return }
        let totalLength = (textView.string as NSString).length
        let clampedLoc = min(max(0, heading.utf16Range.location), totalLength)
        let clampedLen = min(heading.utf16Range.length, max(0, totalLength - clampedLoc))
        let targetRange = NSRange(location: clampedLoc, length: clampedLen)
        window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
        textView.scrollRangeToVisible(targetRange)
        activeCursorLocation = clampedLoc
    }

    // MARK: - Helpers

    /// Convert on-disk `![](. STEM/IMG-uuid.ext)` references to editor embed `![[.STEM/IMG-uuid.ext]]`.
    /// Only converts EdgeMark-format images (path starts with `.`, filename starts with `IMG-`).
    static func imagesToEmbeds(_ text: String) -> String {
        guard text.contains("![") else { return text }
        let pattern = #"!\[[^\]]*\]\((\.[^/)][^)]+/IMG-[A-Za-z0-9\-]+\.[A-Za-z0-9]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed()
        let result = NSMutableString(string: text)
        for match in matches {
            let path = ns.substring(with: match.range(at: 1))
            result.replaceCharacters(in: match.range, with: "![[\(path)]]")
        }
        return result as String
    }

    /// Convert editor embed `![[.STEM/IMG-uuid.ext]]` back to on-disk `![](path)`.
    static func embedsToImages(_ text: String) -> String {
        guard text.contains("![[") else { return text }
        let pattern = #"!\[\[(\.[^/)][^\]]+/IMG-[A-Za-z0-9\-]+\.[A-Za-z0-9]+)\]\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed()
        let result = NSMutableString(string: text)
        for match in matches {
            let path = ns.substring(with: match.range(at: 1))
            result.replaceCharacters(in: match.range, with: "![](\(path))")
        }
        return result as String
    }

    private static func imageData(from pasteboard: NSPasteboard) -> (Data, String)? {
        if let data = pasteboard.data(forType: NSPasteboard.PasteboardType("public.png")) {
            return (data, "png")
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let img = NSImage(data: tiff),
           let rep = NSBitmapImageRep(data: img.tiffRepresentation ?? Data()),
           let png = rep.representation(using: .png, properties: [:])
        {
            return (png, "png")
        }
        return nil
    }
}

// MARK: - Notification names for the editor find bus

extension Notification.Name {
    static let editorFindScrollToRange = Notification.Name("io.github.ender-wang.EdgeMark.editor.findScrollToRange")
    static let editorFindClearHighlights = Notification.Name("io.github.ender-wang.EdgeMark.editor.findClearHighlights")
    static let editorRequestFocus = Notification.Name("io.github.ender-wang.EdgeMark.editor.requestFocus")

    // Formatting-request bus channels — posting these drives the engine's
    // didMarkdown* actions (routed from the ⌘B/⌘I/⌘E/⌘K/⇧⌘X local key monitor).
    static let editorApplyBold = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyBold")
    static let editorApplyItalic = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyItalic")
    static let editorApplyInlineCode = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyInlineCode")
    static let editorApplyLink = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyLink")
    static let editorApplyStrikethrough = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyStrikethrough")
}
