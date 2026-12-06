import MarkdownEngine
import MarkdownEngineCodeBlocks
import MarkdownEngineLatex
import SwiftUI

/// Non-editable Markdown viewer using swift-markdown-engine.
/// Renders note bodies in cards, Peek, and Trash previews.
struct ReadOnlyMarkdownView: View {
    enum Layout {
        case scrolls
        case fitsContent
    }

    let content: String
    var noteFolder: String = ""
    var layout: Layout = .scrolls
    var documentID = "preview"

    var body: some View {
        let appSettings = AppSettings.shared
        // Shared with the live editor so previews match. `.id` rebuilds the view
        // (makeNSView) when the task-checkbox style changes — updateNSView doesn't
        // sync taskCheckbox, so only a full re-apply picks up the new symbols.
        var config = MarkdownEditorConfiguration.makeEdgeMarkConfig(noteFolder: noteFolder)
        config.heightBehavior = switch layout {
        case .scrolls: .scrolls
        case .fitsContent: .fitsContent
        }
        return NativeTextViewWrapper(
            text: .constant(content),
            configuration: config,
            fontName: appSettings.editorFontFamily,
            fontSize: CGFloat(appSettings.editorFontSize),
            documentId: documentID,
            isEditable: false,
        )
        .id(appSettings.taskCheckboxPreset)
    }
}
