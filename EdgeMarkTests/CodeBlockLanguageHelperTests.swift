import Foundation
import XCTest
@testable import EdgeMark

final class CodeBlockLanguageHelperTests: XCTestCase {
    func testReplacingEmptyLanguageWithSwift() {
        let markdown = """
        # Title

        ```
        let x = 1
        ```
        """
        let updated = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 0,
            newLanguage: "swift",
        )
        XCTAssertEqual(
            updated,
            """
            # Title

            ```swift
            let x = 1
            ```
            """,
        )
    }

    func testReplacingExistingLanguagePreservesCRLF() {
        let markdown = "Intro\r\n```js\r\nconsole.log(1)\r\n```\r\n"
        let updated = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 0,
            newLanguage: "typescript",
        )
        XCTAssertEqual(updated, "Intro\r\n```typescript\r\nconsole.log(1)\r\n```\r\n")
    }

    func testReplacingSecondCodeBlockOnly() {
        let markdown = """
        ```swift
        print("first")
        ```

        Middle paragraph

        ```python
        print("second")
        ```
        """
        let updated = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 1,
            newLanguage: "rust",
        )
        XCTAssertEqual(
            updated,
            """
            ```swift
            print("first")
            ```

            Middle paragraph

            ```rust
            print("second")
            ```
            """,
        )
    }

    func testReplacingLanguageOnTildeAndTwoSpaceIndentedFences() {
        let markdown = """
          ~~~bash
        echo "hi"
          ~~~

        ~~~
        plain
        ~~~
        """
        let updatedFirst = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 0,
            newLanguage: "python",
        )
        XCTAssertEqual(
            updatedFirst,
            """
              ~~~python
            echo "hi"
              ~~~

            ~~~
            plain
            ~~~
            """,
        )

        let updatedSecond = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 1,
            newLanguage: "json",
        )
        XCTAssertEqual(
            updatedSecond,
            """
              ~~~bash
            echo "hi"
              ~~~

            ~~~json
            plain
            ~~~
            """,
        )
    }

    func testReplacingLanguageOutOfBoundsOrInvalidReturnsNil() {
        let markdown = "```swift\nlet a = 1\n```"
        XCTAssertNil(CodeBlockLanguageHelper.replacingLanguage(in: markdown, blockIndex: -1, newLanguage: "python"))
        XCTAssertNil(CodeBlockLanguageHelper.replacingLanguage(in: markdown, blockIndex: 1, newLanguage: "python"))
        XCTAssertNil(CodeBlockLanguageHelper.replacingLanguage(in: markdown, blockIndex: 0, newLanguage: " swift "))
        XCTAssertNil(CodeBlockLanguageHelper.replacingLanguage(in: markdown, blockIndex: 0, newLanguage: "sw`ift"))
    }

    func testDisplayNameFormatting() {
        XCTAssertEqual(CodeBlockLanguageHelper.displayName(for: nil), "Plain Text")
        XCTAssertEqual(CodeBlockLanguageHelper.displayName(for: "   "), "Plain Text")
        XCTAssertEqual(CodeBlockLanguageHelper.displayName(for: " TypeScript "), "TypeScript")
        XCTAssertEqual(CodeBlockLanguageHelper.displayName(for: "cpp"), "C++")
        XCTAssertEqual(CodeBlockLanguageHelper.displayName(for: "toml"), "Toml")
        XCTAssertEqual(CodeBlockLanguageHelper.displayName(for: "tsx"), "TSX")
    }

    func testBlockIndexMatchingCodeHandlesTokenStreamOffsets() {
        let markdown = """
        # Heading

        ```swift
        let x = 1
        ```

        Paragraph

        ```python
        print("hi")
        ```
        """

        let resolved = CodeBlockLanguageHelper.blockIndex(
            matchingCode: "print(\"hi\")\n",
            language: "python",
            in: markdown,
        )
        XCTAssertEqual(resolved, 1)
    }

    func testFencedBlocksReturnsExactUTF16RangesAndLanguages() {
        let markdown = """
        Intro

        ```swift
        let x = 1
        ```

        ```
        plain line
        ```

        ```python
        unclosed
        """

        let blocks = CodeBlockLanguageHelper.fencedBlocks(in: markdown)
        XCTAssertEqual(blocks.count, 3)

        let ns = markdown as NSString
        XCTAssertEqual(blocks[0].index, 0)
        XCTAssertEqual(blocks[0].language, "swift")
        XCTAssertEqual(blocks[0].body, "let x = 1")
        XCTAssertEqual(ns.substring(with: blocks[0].utf16Range), "```swift\nlet x = 1\n```")

        XCTAssertEqual(blocks[1].index, 1)
        XCTAssertEqual(blocks[1].language, "")
        XCTAssertEqual(blocks[1].body, "plain line")
        XCTAssertEqual(ns.substring(with: blocks[1].utf16Range), "```\nplain line\n```")

        XCTAssertEqual(blocks[2].index, 2)
        XCTAssertEqual(blocks[2].language, "python")
        XCTAssertEqual(blocks[2].body, "unclosed")
        XCTAssertEqual(ns.substring(with: blocks[2].utf16Range), "```python\nunclosed")
    }

    func testReplacingLanguagePreservesTrailingInfoStringAttributes() {
        let markdown = """
        ```swift title="Example.swift" linenos=true
        let x = 1
        ```
        """

        // Parsing extracts only the language token for badge display.
        let blocks = CodeBlockLanguageHelper.fencedBlocks(in: markdown)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].language, "swift")

        // Switching to Python preserves trailing attributes intact.
        let switchedToPython = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 0,
            newLanguage: "python",
        )
        XCTAssertEqual(
            switchedToPython,
            """
            ```python title="Example.swift" linenos=true
            let x = 1
            ```
            """,
        )

        // Switching to Plain Text clears the language tag while keeping attributes.
        let switchedToPlain = CodeBlockLanguageHelper.replacingLanguage(
            in: markdown,
            blockIndex: 0,
            newLanguage: "",
        )
        XCTAssertEqual(
            switchedToPlain,
            """
            ``` title="Example.swift" linenos=true
            let x = 1
            ```
            """,
        )

        // Switching from attribute-only fence adds the language without clobbering the attribute.
        let restoredSwift = CodeBlockLanguageHelper.replacingLanguage(
            in: switchedToPlain ?? "",
            blockIndex: 0,
            newLanguage: "swift",
        )
        XCTAssertEqual(restoredSwift, markdown)
    }

    func testVisibleBlocksCullsOffscreenBlocksByViewportRange() {
        let markdown = """
        ```swift
        first()
        ```

        Middle paragraph text

        ```python
        second()
        ```

        Trailing text

        ```rust
        third()
        ```
        """
        let blocks = CodeBlockLanguageHelper.fencedBlocks(in: markdown)
        XCTAssertEqual(blocks.count, 3)

        // Viewport covering only the middle block should skip blocks 0 and 2.
        let middleViewport = blocks[1].utf16Range
        let visible = CodeBlockLanguageHelper.visibleBlocks(in: blocks, intersecting: middleViewport)
        XCTAssertEqual(visible.map(\.index), [1])

        // Empty viewport returns nothing; nil viewport falls back to all blocks.
        XCTAssertTrue(CodeBlockLanguageHelper.visibleBlocks(in: blocks, intersecting: NSRange(location: 0, length: 0)).isEmpty)
        XCTAssertEqual(CodeBlockLanguageHelper.visibleBlocks(in: blocks, intersecting: nil).map(\.index), [0, 1, 2])
    }
}
