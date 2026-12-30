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
    var onNavigateNext: (() -> Void)?
    var onNavigatePrevious: (() -> Void)?

    @Environment(NoteStore.self) private var noteStore
    @Environment(DocumentOutlineState.self) private var outline
    @Environment(SelectionBubbleTracker.self) private var bubbleTracker

    private var isOutlineOpen: Bool {
        outline.isOpen && noteStore.selectedNote?.id == stableNoteID
    }

    @State private var text: String
    @State private var saveDebouncer = Debouncer(delay: 1.0)
    @State private var outlineDebouncer = Debouncer(delay: 0.15)
    @State private var slashHandler = SlashCommandHandler()
    @State private var noteNavMonitor: Any?
    @State private var overlayObservers: [NSObjectProtocol] = []
    @State private var cachedCodeBlocks: [CodeBlockLanguageHelper.FencedBlock]
    @State private var cachedCodeBlocksSource: String
    @State private var codeBlockSelections: [CodeBlockSelection] = []
    @State private var editorViewportWidth: CGFloat = 0
    @State private var isHoveringOverlay = false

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
        self.onNavigateNext = onNavigateNext
        self.onNavigatePrevious = onNavigatePrevious
        let displayText = Self.imagesToEmbeds(initialContent)
        _text = State(initialValue: displayText)
        _stableNoteID = State(initialValue: noteID)
        _cachedCodeBlocks = State(initialValue: CodeBlockLanguageHelper.fencedBlocks(in: displayText))
        _cachedCodeBlocksSource = State(initialValue: displayText)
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
                applyHeadingRequest: .editorApplyHeading,
                applyHighlightRequest: .editorApplyHighlight,
                applyStrikethroughRequest: .editorApplyStrikethrough,
                applyInlineCodeRequest: .editorApplyInlineCode,
                applyBlockquoteRequest: .editorApplyBlockquote,
                applyLinkRequest: .editorApplyLink,
                selectionBoldDidChange: .editorSelectionBoldDidChange,
                selectionItalicDidChange: .editorSelectionItalicDidChange,
                selectionHighlightDidChange: .editorSelectionHighlightDidChange,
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

        let rebuildIdentity = EditorRebuildIdentity(
            taskCheckboxPreset: appSettings.taskCheckboxPreset.rawValue,
            spellChecking: appSettings.spellCheckingEnabled,
            grammarChecking: appSettings.grammarCheckingEnabled,
            spellingCorrection: appSettings.automaticSpellingCorrectionEnabled,
            quoteSubstitution: appSettings.automaticQuoteSubstitutionEnabled,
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
                onCodeBlockSelectionChange: { selections in
                    if activeEditorTextView() != nil {
                        refreshCodeBlockOverlays()
                    } else {
                        codeBlockSelections = selections
                    }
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
                isCursorExcluded: { pointInWindow in
                    isHoveringOverlay
                        || bubbleTracker.isHovering
                        || bubbleTracker.containsAppKitWindowPoint(pointInWindow)
                },
            )
            // These configuration values are consulted when the native text view is
            // created but are not synchronized by the engine's updateNSView. Rebuild
            // only when one changes so Settings and AppKit menu toggles apply live.
            .id(rebuildIdentity)
            .onChange(of: text) { _, newText in
                slashHandler.contentDidSynchronize(newText)
                let noteIDSnapshot = stableNoteID
                saveDebouncer.call { [onContentChanged] in
                    // Convert display-layer ![[path]] embeds back to on-disk ![]( path) before saving.
                    let storage = Self.embedsToImages(newText)
                    onContentChanged(noteIDSnapshot, storage)
                }
                if isOutlineOpen {
                    outlineDebouncer.call {
                        guard isOutlineOpen else { return }
                        refreshOutline(for: newText)
                    }
                }
                updateCachedCodeBlocks(for: newText)
                DispatchQueue.main.async {
                    refreshCodeBlockOverlays()
                }
            }
            .onChange(of: editorViewportWidth) { _, _ in
                DispatchQueue.main.async {
                    refreshCodeBlockOverlays()
                }
            }
            .onChange(of: rebuildIdentity) { _, _ in
                DispatchQueue.main.async {
                    if isOutlineOpen { outline.trackViewport(in: activeEditorTextView()) }
                    refreshCodeBlockOverlays()
                }
            }
            .onChange(of: pendingReload) { _, newContent in
                guard let newContent else { return }
                slashHandler.dismiss()
                bubbleTracker.hide()
                saveDebouncer.cancel()
                outlineDebouncer.cancel()
                let displayText = Self.imagesToEmbeds(newContent)
                text = displayText
                if isOutlineOpen {
                    refreshOutline(for: displayText)
                }
                updateCachedCodeBlocks(for: displayText)
                pendingReload = nil
            }
            .onChange(of: isOutlineOpen, initial: true) { _, isVisible in
                outlineDebouncer.cancel()
                guard isVisible else { return }
                refreshOutline(for: text)
            }
            .onChange(of: showFindBar.wrappedValue) { _, _ in
                syncBubbleSuppression()
            }
            .onChange(of: appSettings.floatingToolbarEnabled) { _, _ in
                syncBubbleSuppression()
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
            .overlay {
                ForEach(codeBlockSelections) { selection in
                    let visibleRight = editorViewportWidth > 0
                        ? min(selection.rect.maxX, editorViewportWidth)
                        : selection.rect.maxX
                    let clampedLeft = max(0, selection.rect.minX)
                    let clampedWidth = max(0, visibleRight - clampedLeft)

                    Color.clear
                        .frame(width: clampedWidth, height: selection.rect.height)
                        .overlay(alignment: .topTrailing) {
                            CodeBlockOverlayBar(
                                selection: selection,
                                onSelectLanguage: { _, newLanguage in
                                    applyCodeBlockLanguage(newLanguage, for: selection)
                                },
                                onCopy: { code in
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(code, forType: .string)
                                },
                            )
                            .onHover { isHoveringOverlay = $0 }
                            .onDisappear { isHoveringOverlay = false }
                            .padding(.top, 6)
                            .padding(.trailing, 8)
                        }
                        .position(x: clampedLeft + clampedWidth / 2, y: selection.rect.midY)
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(editorViewportWidth - newWidth) > 0.5 {
                    editorViewportWidth = newWidth
                }
            }
            .clipped()

            // Find bar overlay — slides in from the bottom when showFindBar is true.
            if showFindBar.wrappedValue {
                FindBarView(isPresented: showFindBar, editorText: $text)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: showFindBar.wrappedValue)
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
            installOverlayObservers()
            noteStore.registerSlashCommandDismisser(ownerID: stableNoteID) {
                guard slashHandler.isActive else { return false }
                slashHandler.dismiss()
                return true
            }
            slashHandler.onActiveChange = { _ in
                syncBubbleSuppression()
            }
            bubbleTracker.start(
                ownerID: stableNoteID,
                textViewProvider: { activeEditorTextView() },
                onAction: { action in handleBubbleAction(action) },
            )
            syncBubbleSuppression()
            DispatchQueue.main.async {
                if isOutlineOpen { outline.trackViewport(in: activeEditorTextView()) }
                refreshCodeBlockOverlays()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                refreshCodeBlockOverlays()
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
            noteStore.unregisterSlashCommandDismisser(ownerID: stableNoteID)
            slashHandler.onActiveChange = nil
            slashHandler.dismiss()
            bubbleTracker.stop(ownerID: stableNoteID)
            removeOverlayObservers()
            if let m = noteNavMonitor {
                NSEvent.removeMonitor(m); noteNavMonitor = nil
            }
        }
    }

    // MARK: - Document Outline & Code Block Overlays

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

    private func refreshOutline(for source: String) {
        outline.headings = MarkdownOutlineParser.parseHeadings(in: source)
        outline.trackViewport(in: activeEditorTextView())
    }

    private func installOverlayObservers() {
        removeOverlayObservers()
        let center = NotificationCenter.default
        let viewportObservers = [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { notification in
                guard let clip = notification.object as? NSClipView,
                      let editor = activeEditorTextView(), clip === editor.enclosingScrollView?.contentView
                else { return }
                if isOutlineOpen {
                    // Let TextKit finish laying out the new viewport before hit-testing it.
                    DispatchQueue.main.async { [weak editor] in
                        guard let editor, isOutlineOpen else { return }
                        outline.trackViewport(in: editor)
                    }
                }
                refreshCodeBlockOverlays()
            }
        }
        let selObs = center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: nil, queue: .main) { notification in
            guard let tv = notification.object as? NSTextView,
                  tv === activeEditorTextView()
            else { return }
            if isOutlineOpen { outline.interruptScroll() }
            refreshCodeBlockOverlays()
        }
        let scrollObs = center.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: nil, queue: .main) { notification in
            guard let scroll = notification.object as? NSScrollView,
                  scroll === activeEditorTextView()?.enclosingScrollView else { return }
            if isOutlineOpen { outline.interruptScroll() }
        }
        overlayObservers = viewportObservers + [selObs, scrollObs]
    }

    private func removeOverlayObservers() {
        for observer in overlayObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        overlayObservers.removeAll()
    }

    private func updateCachedCodeBlocks(for source: String) {
        guard cachedCodeBlocksSource != source else { return }
        cachedCodeBlocksSource = source
        cachedCodeBlocks = CodeBlockLanguageHelper.fencedBlocks(in: source)
    }

    private func refreshCodeBlockOverlays() {
        guard let textView = activeEditorTextView(),
              let scrollView = textView.enclosingScrollView,
              let tlm = textView.textLayoutManager
        else { return }

        let clipView = scrollView.contentView
        guard clipView.bounds.width > 1, clipView.bounds.height > 1 else { return }

        let currentSource = textView.string
        let nsText = currentSource as NSString
        guard nsText.length > 0 else {
            if !cachedCodeBlocks.isEmpty || !cachedCodeBlocksSource.isEmpty {
                cachedCodeBlocks = []
                cachedCodeBlocksSource = ""
            }
            if !codeBlockSelections.isEmpty {
                codeBlockSelections = []
            }
            return
        }

        // Reuse the cached fenced-block scan across scroll, resize, and cursor moves;
        // re-parse only when the underlying document text actually changes.
        updateCachedCodeBlocks(for: currentSource)
        guard !cachedCodeBlocks.isEmpty else {
            if !codeBlockSelections.isEmpty {
                codeBlockSelections = []
            }
            return
        }

        // Cull to blocks intersecting TextKit 2's laid-out viewport range so large
        // notes never force layout for off-screen code blocks.
        let visibleRange: NSRange? = if let viewportRange = tlm.textViewportLayoutController.viewportRange {
            NSRange(
                location: tlm.offset(from: tlm.documentRange.location, to: viewportRange.location),
                length: tlm.offset(from: viewportRange.location, to: viewportRange.endLocation),
            )
        } else {
            nil
        }
        let candidateBlocks = CodeBlockLanguageHelper.visibleBlocks(
            in: cachedCodeBlocks,
            intersecting: visibleRange,
        )

        let scrollOffset = clipView.bounds.origin
        let containerLeft = textView.convert(NSPoint(x: textView.textContainerOrigin.x, y: 0), to: clipView).x - scrollOffset.x
        let containerWidth = max(textView.textContainer?.containerSize.width ?? clipView.bounds.width, 0)

        var computed: [CodeBlockSelection] = []
        for block in candidateBlocks {
            guard NSMaxRange(block.utf16Range) <= nsText.length,
                  let startLoc = tlm.location(tlm.documentRange.location, offsetBy: block.utf16Range.location),
                  let endLoc = tlm.location(tlm.documentRange.location, offsetBy: NSMaxRange(block.utf16Range))
            else { continue }

            var unionRect = NSRect.null
            tlm.enumerateTextLayoutFragments(from: startLoc, options: [.ensuresLayout]) { fragment in
                let fragRange = fragment.rangeInElement
                if fragRange.location.compare(endLoc) == .orderedDescending
                    || (fragRange.location.compare(endLoc) == .orderedSame && !unionRect.isNull)
                {
                    return false
                }
                unionRect = unionRect.isNull ? fragment.layoutFragmentFrame : unionRect.union(fragment.layoutFragmentFrame)
                return fragRange.endLocation.compare(endLoc) == .orderedAscending
            }

            guard !unionRect.isNull, unionRect.height > 0 else { continue }
            unionRect.origin.x += textView.textContainerOrigin.x
            unionRect.origin.y += textView.textContainerOrigin.y
            var rect = textView.convert(unionRect, to: clipView)
            rect.origin.y -= scrollOffset.y
            rect.origin.x = containerLeft
            rect.size.width = containerWidth

            guard rect.maxY >= -20, rect.minY <= clipView.bounds.height + 20 else { continue }
            computed.append(
                CodeBlockSelection(
                    id: block.index,
                    rect: rect,
                    language: block.language.isEmpty ? nil : block.language,
                    code: block.body,
                ),
            )
        }

        if !Self.areSelectionsEquivalent(codeBlockSelections, computed) {
            codeBlockSelections = computed
        }
    }

    private static func areSelectionsEquivalent(
        _ lhs: [CodeBlockSelection],
        _ rhs: [CodeBlockSelection],
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            guard a.id == b.id,
                  a.language == b.language,
                  a.code == b.code,
                  abs(a.rect.minX - b.rect.minX) < 0.5,
                  abs(a.rect.minY - b.rect.minY) < 0.5,
                  abs(a.rect.width - b.rect.width) < 0.5,
                  abs(a.rect.height - b.rect.height) < 0.5
            else { return false }
        }
        return true
    }

    private func applyCodeBlockLanguage(_ newLanguage: String, for selection: CodeBlockSelection) {
        if let updated = CodeBlockLanguageHelper.replacingLanguage(
            in: text,
            blockIndex: selection.id,
            newLanguage: newLanguage,
        ) {
            text = updated
            return
        }

        var occurrence = 0
        for item in codeBlockSelections {
            if item.id == selection.id {
                break
            }
            if item.language == selection.language, item.code == selection.code {
                occurrence += 1
            }
        }
        guard let blockIndex = CodeBlockLanguageHelper.blockIndex(
                  matchingCode: selection.code,
                  language: selection.language,
                  occurrenceIndex: occurrence,
                  in: text,
              ),
              let updated = CodeBlockLanguageHelper.replacingLanguage(
                  in: text,
                  blockIndex: blockIndex,
                  newLanguage: newLanguage,
              )
        else { return }
        text = updated
    }

    // MARK: - Selection Formatting Toolbar

    private func syncBubbleSuppression() {
        guard bubbleTracker.isOwner(stableNoteID) else { return }
        bubbleTracker.isSuppressed = !AppSettings.shared.floatingToolbarEnabled
            || showFindBar.wrappedValue
            || slashHandler.isActive
    }

    private func handleBubbleAction(_ action: SelectionBubbleBar.Action) {
        guard let textView = activeEditorTextView() else { return }
        textView.window?.makeFirstResponder(textView)

        switch action {
        case .copy:
            textView.copy(nil)
            bubbleTracker.restoreArrowCursorIfPointerInside(window: textView.window)
            return
        case .bold:
            NotificationCenter.default.post(name: .editorApplyBold, object: nil)
        case .italic:
            NotificationCenter.default.post(name: .editorApplyItalic, object: nil)
        case .highlight:
            NotificationCenter.default.post(name: .editorApplyHighlight, object: nil)
        case .strikethrough:
            NotificationCenter.default.post(name: .editorApplyStrikethrough, object: nil)
        case .inlineCode:
            NotificationCenter.default.post(name: .editorApplyInlineCode, object: nil)
        case .link:
            NotificationCenter.default.post(name: .editorApplyLink, object: nil)
        case let .heading(level):
            guard (1 ... 3).contains(level) else { return }
            NotificationCenter.default.post(
                name: .editorApplyHeading,
                object: nil,
                userInfo: ["level": level],
            )
        case .blockquote:
            NotificationCenter.default.post(name: .editorApplyBlockquote, object: nil)
        case .taskList, .codeBlock, .clearFormatting:
            return
        }

        DispatchQueue.main.async {
            bubbleTracker.refreshNow(recomputeFormatting: true)
            bubbleTracker.restoreArrowCursorIfPointerInside(window: textView.window)
        }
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
    static let editorApplyHeading = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyHeading")
    static let editorApplyHighlight = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyHighlight")
    static let editorApplyInlineCode = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyInlineCode")
    static let editorApplyBlockquote = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyBlockquote")
    static let editorApplyLink = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyLink")
    static let editorApplyStrikethrough = Notification.Name("io.github.ender-wang.EdgeMark.editor.applyStrikethrough")

    static let editorSelectionBoldDidChange = Notification.Name("io.github.ender-wang.EdgeMark.editor.selectionBoldDidChange")
    static let editorSelectionItalicDidChange = Notification.Name("io.github.ender-wang.EdgeMark.editor.selectionItalicDidChange")
    static let editorSelectionHighlightDidChange = Notification.Name("io.github.ender-wang.EdgeMark.editor.selectionHighlightDidChange")
}
