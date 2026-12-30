import Foundation

nonisolated struct MarkdownHeadingItem: Identifiable, Equatable, Sendable {
    let id: String
    let level: Int
    let title: String
    let utf16Range: NSRange
    let lineNumber: Int
}

nonisolated enum MarkdownOutlineParser {
    /// Parses ATX headings (`#` through `######`) from Markdown source.
    ///
    /// Ignores YAML front matter at document start (`---` closed by `---` or `...`)
    /// and fenced code blocks (`` ``` `` or `~~~`). Computes exact UTF-16 `NSRange`
    /// values against `markdown as NSString` so CJK and emoji offsets remain accurate.
    static func parseHeadings(in markdown: String) -> [MarkdownHeadingItem] {
        let nsText = markdown as NSString
        let totalLength = nsText.length
        guard totalLength > 0 else { return [] }

        var lineRanges: [(range: NSRange, text: String)] = []
        var cursor = 0
        while cursor < totalLength {
            var lineStart = 0
            var lineEnd = 0
            var contentsEnd = 0
            nsText.getLineStart(
                &lineStart,
                end: &lineEnd,
                contentsEnd: &contentsEnd,
                for: NSRange(location: cursor, length: 0),
            )
            let range = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let lineText = nsText.substring(with: range)
            lineRanges.append((range: range, text: lineText))
            if lineEnd <= cursor {
                break
            }
            cursor = lineEnd
        }

        var startIndex = 0
        if let frontMatterEndIndex = yamlFrontMatterEndLineIndex(in: lineRanges) {
            startIndex = frontMatterEndIndex + 1
        }

        var headings: [MarkdownHeadingItem] = []
        var activeFence: (char: Character, length: Int)?

        for index in startIndex ..< lineRanges.count {
            let line = lineRanges[index].text
            let range = lineRanges[index].range
            let lineNumber = index + 1

            if let fence = activeFence {
                if isClosingFence(line, char: fence.char, minLength: fence.length) {
                    activeFence = nil
                }
                continue
            }

            if let openingFence = parseOpeningFence(line) {
                activeFence = openingFence
                continue
            }

            if let parsed = parseATXHeading(line) {
                let id = "\(lineNumber)-\(range.location)"
                headings.append(
                    MarkdownHeadingItem(
                        id: id,
                        level: parsed.level,
                        title: parsed.title,
                        utf16Range: range,
                        lineNumber: lineNumber,
                    ),
                )
            }
        }

        return headings
    }

    /// Headings are in document order. Find the last one at or above the
    /// viewport's reading position without scanning the whole outline on scroll.
    static func activeHeadingID(for utf16Location: Int, in headings: [MarkdownHeadingItem]) -> String? {
        var lower = 0
        var upper = headings.count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            if headings[mid].utf16Range.location <= utf16Location {
                lower = mid + 1
            } else {
                upper = mid
            }
        }
        return lower == 0 ? nil : headings[lower - 1].id
    }

    // MARK: - Front Matter & Fences

    private static func yamlFrontMatterEndLineIndex(
        in lines: [(range: NSRange, text: String)],
    ) -> Int? {
        guard let first = lines.first?.text,
              trimTrailingHorizontalWhitespace(first) == "---"
        else {
            return nil
        }

        for index in 1 ..< lines.count {
            let trimmed = trimTrailingHorizontalWhitespace(lines[index].text)
            if trimmed == "---" || trimmed == "..." {
                return index
            }
        }

        return nil
    }

    private static func parseOpeningFence(_ line: String) -> (char: Character, length: Int)? {
        guard let afterIndent = stripLeadingSpaces(line, maxSpaces: 3),
              let first = afterIndent.first,
              first == "`" || first == "~"
        else {
            return nil
        }

        let fenceLength = afterIndent.prefix(while: { $0 == first }).count
        guard fenceLength >= 3 else { return nil }

        // CommonMark: backtick info strings cannot contain backticks.
        if first == "`" {
            let info = afterIndent.dropFirst(fenceLength)
            if info.contains("`") {
                return nil
            }
        }

        return (char: first, length: fenceLength)
    }

    private static func isClosingFence(_ line: String, char: Character, minLength: Int) -> Bool {
        guard let afterIndent = stripLeadingSpaces(line, maxSpaces: 3) else {
            return false
        }
        let fenceLength = afterIndent.prefix(while: { $0 == char }).count
        guard fenceLength >= minLength else { return false }
        let remainder = afterIndent.dropFirst(fenceLength)
        return remainder.allSatisfy { $0 == " " || $0 == "\t" }
    }

    // MARK: - ATX Heading Parsing

    private static func parseATXHeading(_ line: String) -> (level: Int, title: String)? {
        guard let afterIndent = stripLeadingSpaces(line, maxSpaces: 3) else {
            return nil
        }

        let hashCount = afterIndent.prefix(while: { $0 == "#" }).count
        guard (1 ... 6).contains(hashCount) else {
            return nil
        }

        let afterHashes = afterIndent.dropFirst(hashCount)
        guard let separator = afterHashes.first, separator == " " || separator == "\t" else {
            return nil
        }

        var content = String(afterHashes.drop(while: { $0 == " " || $0 == "\t" }))
        content = stripTrailingATXHashes(from: content)
        content = stripInlineMarkdownMarkers(from: content)
        content = content.trimmingCharacters(in: .whitespaces)

        guard !content.isEmpty else { return nil }
        return (level: hashCount, title: content)
    }

    private static func stripLeadingSpaces(_ line: String, maxSpaces: Int) -> Substring? {
        var index = line.startIndex
        var spaceCount = 0
        while index < line.endIndex, line[index] == " " {
            spaceCount += 1
            if spaceCount > maxSpaces {
                return nil
            }
            index = line.index(after: index)
        }
        return line[index...]
    }

    private static func trimTrailingHorizontalWhitespace(_ string: String) -> String {
        var end = string.endIndex
        while end > string.startIndex {
            let prev = string.index(before: end)
            let ch = string[prev]
            if ch == " " || ch == "\t" {
                end = prev
            } else {
                break
            }
        }
        return String(string[..<end])
    }

    private static func stripTrailingATXHashes(from text: String) -> String {
        let trimmed = trimTrailingHorizontalWhitespace(text)
        guard trimmed.last == "#" else { return trimmed }

        var hashStart = trimmed.endIndex
        while hashStart > trimmed.startIndex {
            let prev = trimmed.index(before: hashStart)
            if trimmed[prev] == "#" {
                hashStart = prev
            } else {
                break
            }
        }

        if hashStart == trimmed.startIndex {
            return ""
        }

        let beforeHashes = trimmed[trimmed.index(before: hashStart)]
        if beforeHashes == " " || beforeHashes == "\t" {
            return trimTrailingHorizontalWhitespace(String(trimmed[..<hashStart]))
        }

        return trimmed
    }

    private static func stripInlineMarkdownMarkers(from text: String) -> String {
        let patterns = [
            #"\*\*(.+?)\*\*"#,
            #"__(.+?)__"#,
            #"~~(.+?)~~"#,
            #"==(.+?)=="#,
            #"`([^`]+)`"#,
            #"(?<!\*)\*([^*]+)\*(?!\*)"#,
            #"(?<![\p{L}\p{N}])_([^_]+)_(?![\p{L}\p{N}])"#,
        ]

        var result = text
        var changed = true
        var passes = 0

        // Repeat a bounded number of passes so nested markers like ***Bold Italic*** unwrap cleanly.
        while changed, passes < 4 {
            changed = false
            passes += 1
            for pattern in patterns {
                let updated = result.replacingOccurrences(
                    of: pattern,
                    with: "$1",
                    options: .regularExpression,
                )
                if updated != result {
                    result = updated
                    changed = true
                }
            }
        }

        return result
    }
}
