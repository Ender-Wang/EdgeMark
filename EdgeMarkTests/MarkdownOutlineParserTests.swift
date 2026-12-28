import Foundation
import XCTest
@testable import EdgeMark

final class MarkdownOutlineParserTests: XCTestCase {
    func testEmptyDocumentReturnsNoHeadings() {
        XCTAssertTrue(MarkdownOutlineParser.parseHeadings(in: "").isEmpty)
        XCTAssertNil(MarkdownOutlineParser.activeHeadingID(for: 0, in: []))
    }

    func testParsesAllHeadingLevelsWithOptionalLeadingSpaces() {
        let markdown = """
        # Level 1
         ## Level 2
          ### Level 3
           #### Level 4
        #####\tLevel 5
        ###### Level 6
            # Indented 4 Spaces Not Heading
        ####### Seven Hashes Not Heading
        #NoSpaceAfterHash
        """

        let headings = MarkdownOutlineParser.parseHeadings(in: markdown)
        XCTAssertEqual(headings.map(\.level), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(
            headings.map(\.title),
            ["Level 1", "Level 2", "Level 3", "Level 4", "Level 5", "Level 6"],
        )
        XCTAssertEqual(headings.map(\.lineNumber), [1, 2, 3, 4, 5, 6])
    }

    func testStripsTrailingATXHashesAndInlineMarkdownMarkers() {
        let markdown = """
        # **Bold** and __Strong__ ##
        ## *Italic* _Emphasized_ `Code` ~~Strike~~ ==Highlight== ###
        ### ***Nested***
        #### Keep C# Sharp#
        ##### snake_case_name
        ######   ####
        """

        let headings = MarkdownOutlineParser.parseHeadings(in: markdown)
        XCTAssertEqual(
            headings.map(\.title),
            [
                "Bold and Strong",
                "Italic Emphasized Code Strike Highlight",
                "Nested",
                "Keep C# Sharp#",
                "snake_case_name",
            ],
        )
    }

    func testIgnoresYAMLFrontMatterWithDashesOrDots() {
        let dashFrontMatter = """
        ---
        title: Sample
        # Not a heading inside YAML
        ---
        # Real Heading
        """

        let dotFrontMatter = """
        ---
        # Also ignored
        ...
        ## Second Real Heading
        """

        let unclosedRule = """
        ---
        # Heading After Thematic Break
        """

        let headings1 = MarkdownOutlineParser.parseHeadings(in: dashFrontMatter)
        XCTAssertEqual(headings1.map(\.title), ["Real Heading"])
        XCTAssertEqual(headings1.map(\.lineNumber), [5])

        let headings2 = MarkdownOutlineParser.parseHeadings(in: dotFrontMatter)
        XCTAssertEqual(headings2.map(\.title), ["Second Real Heading"])
        XCTAssertEqual(headings2.map(\.lineNumber), [4])

        let headings3 = MarkdownOutlineParser.parseHeadings(in: unclosedRule)
        XCTAssertEqual(headings3.map(\.title), ["Heading After Thematic Break"])
    }

    func testIgnoresFencedCodeBlocksBackticksAndTildes() {
        let markdown = """
        # Before Code

        ```python
        # Python comment should be ignored
        ## Another comment
        ```

        ~~~markdown
        # Inside tilde fence
        ~~~

        ````markdown
        ```
        # Still inside 4-backtick fence
        ```
        ````

        ## After Code
        """

        let headings = MarkdownOutlineParser.parseHeadings(in: markdown)
        XCTAssertEqual(headings.map(\.title), ["Before Code", "After Code"])
        XCTAssertEqual(headings.map(\.level), [1, 2])
    }

    func testUTF16NSRangeAccuracyWithCJKAndEmojiAndCRLF() {
        let markdown = "前缀 😀\r\n# 第一章 😀 Title\r\n正文内容 🚀✨\r\n## 第二节 中文"
        let nsText = markdown as NSString
        let headings = MarkdownOutlineParser.parseHeadings(in: markdown)

        XCTAssertEqual(headings.count, 2)

        XCTAssertEqual(nsText.substring(with: headings[0].utf16Range), "# 第一章 😀 Title")
        XCTAssertEqual(headings[0].lineNumber, 2)

        XCTAssertEqual(nsText.substring(with: headings[1].utf16Range), "## 第二节 中文")
        XCTAssertEqual(headings[1].lineNumber, 4)

        let repeated = "# Same\n# Same"
        let repeatedHeadings = MarkdownOutlineParser.parseHeadings(in: repeated)
        XCTAssertEqual(repeatedHeadings.count, 2)
        XCTAssertNotEqual(repeatedHeadings[0].id, repeatedHeadings[1].id)
    }

    func testActiveHeadingIDForCursorLocation() {
        let markdown = "Intro\n# One\nBody 1\n## Two\nBody 2\n### Three"
        let headings = MarkdownOutlineParser.parseHeadings(in: markdown)
        XCTAssertEqual(headings.count, 3)

        XCTAssertNil(MarkdownOutlineParser.activeHeadingID(for: 0, in: headings))
        XCTAssertNil(MarkdownOutlineParser.activeHeadingID(for: headings[0].utf16Range.location - 1, in: headings))

        XCTAssertEqual(
            MarkdownOutlineParser.activeHeadingID(for: headings[0].utf16Range.location, in: headings),
            headings[0].id,
        )
        XCTAssertEqual(
            MarkdownOutlineParser.activeHeadingID(for: headings[1].utf16Range.location - 1, in: headings),
            headings[0].id,
        )
        XCTAssertEqual(
            MarkdownOutlineParser.activeHeadingID(for: headings[1].utf16Range.location + 2, in: headings),
            headings[1].id,
        )
        XCTAssertEqual(
            MarkdownOutlineParser.activeHeadingID(for: (markdown as NSString).length, in: headings),
            headings[2].id,
        )
    }

    // MARK: - Shortcut Routing (Column Mode & Custom Bindings)

    @MainActor
    func testCommandShiftCRoutingInSinglePageAndColumnMode() {
        // Browser only (no note open): Copy Paths wins.
        XCTAssertEqual(
            SidePanelController.resolveCommandShiftCAction(
                hasSelectedNote: false,
                isShowingTrash: false,
                isWideColumnLayout: false,
                isEditorFocused: false,
                isFieldEditorFocused: false,
                hasBrowserSelection: true,
                matchesCopyPathsShortcut: true,
                matchesOutlineShortcut: true,
                matchesOtherConfigurableShortcut: false,
            ),
            .copySelectedPaths,
        )

        // Single-page editor: Outline wins.
        XCTAssertEqual(
            SidePanelController.resolveCommandShiftCAction(
                hasSelectedNote: true,
                isShowingTrash: false,
                isWideColumnLayout: false,
                isEditorFocused: false,
                isFieldEditorFocused: false,
                hasBrowserSelection: true,
                matchesCopyPathsShortcut: true,
                matchesOutlineShortcut: true,
                matchesOtherConfigurableShortcut: false,
            ),
            .toggleOutline,
        )

        // Wide Column mode with browser focus & selection: Copy Paths wins.
        XCTAssertEqual(
            SidePanelController.resolveCommandShiftCAction(
                hasSelectedNote: true,
                isShowingTrash: false,
                isWideColumnLayout: true,
                isEditorFocused: false,
                isFieldEditorFocused: false,
                hasBrowserSelection: true,
                matchesCopyPathsShortcut: true,
                matchesOutlineShortcut: true,
                matchesOtherConfigurableShortcut: false,
            ),
            .copySelectedPaths,
        )

        // Wide Column mode with editor focus: Outline wins.
        XCTAssertEqual(
            SidePanelController.resolveCommandShiftCAction(
                hasSelectedNote: true,
                isShowingTrash: false,
                isWideColumnLayout: true,
                isEditorFocused: true,
                isFieldEditorFocused: false,
                hasBrowserSelection: true,
                matchesCopyPathsShortcut: true,
                matchesOutlineShortcut: true,
                matchesOtherConfigurableShortcut: false,
            ),
            .toggleOutline,
        )

        // User rebound another configurable shortcut (e.g. Previous/Next Note) to ⇧⌘C:
        // Outline yields so the custom binding is not shadowed.
        XCTAssertEqual(
            SidePanelController.resolveCommandShiftCAction(
                hasSelectedNote: true,
                isShowingTrash: false,
                isWideColumnLayout: false,
                isEditorFocused: true,
                isFieldEditorFocused: false,
                hasBrowserSelection: false,
                matchesCopyPathsShortcut: false,
                matchesOutlineShortcut: true,
                matchesOtherConfigurableShortcut: true,
            ),
            .passThrough,
        )

        // Field editor (Find bar / inline rename) or Trash: passes through.
        XCTAssertEqual(
            SidePanelController.resolveCommandShiftCAction(
                hasSelectedNote: true,
                isShowingTrash: false,
                isWideColumnLayout: false,
                isEditorFocused: true,
                isFieldEditorFocused: true,
                hasBrowserSelection: false,
                matchesCopyPathsShortcut: true,
                matchesOutlineShortcut: true,
                matchesOtherConfigurableShortcut: false,
            ),
            .passThrough,
        )
    }
}
