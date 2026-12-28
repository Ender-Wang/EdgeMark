import Foundation

nonisolated enum CodeBlockLanguageHelper {
    struct LanguageOption: Identifiable, Hashable, Sendable {
        let id: String
        let label: String
    }

    struct FencedBlock: Equatable, Sendable {
        let index: Int
        let language: String
        let body: String
        let utf16Range: NSRange
    }

    static let commonLanguages: [LanguageOption] = [
        LanguageOption(id: "", label: "Plain Text"),
        LanguageOption(id: "swift", label: "Swift"),
        LanguageOption(id: "python", label: "Python"),
        LanguageOption(id: "typescript", label: "TypeScript"),
        LanguageOption(id: "javascript", label: "JavaScript"),
        LanguageOption(id: "bash", label: "Bash"),
        LanguageOption(id: "json", label: "JSON"),
        LanguageOption(id: "yaml", label: "YAML"),
        LanguageOption(id: "sql", label: "SQL"),
        LanguageOption(id: "rust", label: "Rust"),
        LanguageOption(id: "go", label: "Go"),
        LanguageOption(id: "html", label: "HTML"),
        LanguageOption(id: "css", label: "CSS"),
        LanguageOption(id: "markdown", label: "Markdown"),
        LanguageOption(id: "c", label: "C"),
        LanguageOption(id: "cpp", label: "C++"),
        LanguageOption(id: "java", label: "Java"),
        LanguageOption(id: "kotlin", label: "Kotlin"),
    ]

    private static let labelByID: [String: String] = Dictionary(
        uniqueKeysWithValues: commonLanguages.map { ($0.id, $0.label) },
    )

    /// Returns a human-readable label for a fenced code block language tag.
    static func displayName(for language: String?) -> String {
        let trimmed = language?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return "Plain Text" }

        let normalized = trimmed.lowercased()
        if let label = labelByID[normalized] {
            return label
        }

        return trimmed.count <= 3 ? trimmed.uppercased() : trimmed.capitalized
    }

    /// Replaces the language tag in the opening fence info-string of the `blockIndex`-th
    /// (0-based) fenced code block in `markdown` with trimmed `newLanguage`, preserving
    /// any trailing attributes (such as `title="Example.swift"`).
    ///
    /// Returns `nil` when `blockIndex` is out of bounds or when the replacement
    /// would produce the exact same opening fence line.
    static func replacingLanguage(
        in markdown: String,
        blockIndex: Int,
        newLanguage: String,
    ) -> String? {
        guard blockIndex >= 0 else { return nil }

        let nsText = markdown as NSString
        let totalLength = nsText.length
        guard totalLength > 0 else { return nil }

        var currentBlockIndex = 0
        var activeFence: (char: Character, length: Int)?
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

            let lineRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let lineText = nsText.substring(with: lineRange)

            if let fence = activeFence {
                if isClosingFence(lineText, char: fence.char, minLength: fence.length) {
                    activeFence = nil
                }
            } else if let opening = parseOpeningFence(lineText) {
                if currentBlockIndex == blockIndex {
                    let trimmedLanguage = newLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
                    if opening.char == "`", trimmedLanguage.contains("`") {
                        return nil
                    }
                    let info = String(lineText.dropFirst(opening.prefix.count))
                    let parsedInfo = parseInfoString(info)
                    let updatedOpeningLine: String = if trimmedLanguage.isEmpty {
                        if parsedInfo.trailingMetadata.isEmpty {
                            opening.prefix
                        } else {
                            "\(opening.prefix)\(parsedInfo.trailingMetadata)"
                        }
                    } else {
                        "\(opening.prefix)\(parsedInfo.leadingWhitespace)\(trimmedLanguage)\(parsedInfo.trailingMetadata)"
                    }
                    guard updatedOpeningLine != lineText else { return nil }
                    return nsText.replacingCharacters(in: lineRange, with: updatedOpeningLine)
                }

                currentBlockIndex += 1
                activeFence = (char: opening.char, length: opening.length)
            }

            if lineEnd <= cursor {
                break
            }
            cursor = lineEnd
        }

        return nil
    }

    /// Returns only the cached fenced blocks whose UTF-16 range intersects `visibleRange`.
    /// Assumes `blocks` is sorted by ascending `utf16Range.location` (as returned by `fencedBlocks(in:)`).
    static func visibleBlocks(
        in blocks: [FencedBlock],
        intersecting visibleRange: NSRange?,
    ) -> [FencedBlock] {
        guard let visibleRange else { return blocks }
        guard visibleRange.length > 0 else { return [] }
        let visibleEnd = NSMaxRange(visibleRange)

        var result: [FencedBlock] = []
        for block in blocks {
            if block.utf16Range.location > visibleEnd {
                break
            }
            if NSIntersectionRange(block.utf16Range, visibleRange).length > 0 {
                result.append(block)
            }
        }
        return result
    }

    /// Resolves the 0-based fenced code block index matching `language` and `code`
    /// (used because `MarkdownEngine`'s `CodeBlockSelection.id` is a token-stream
    /// index rather than a 0-based code block index).
    static func blockIndex(
        matchingCode targetCode: String,
        language targetLanguage: String?,
        occurrenceIndex: Int = 0,
        in markdown: String,
    ) -> Int? {
        guard occurrenceIndex >= 0 else { return nil }
        let blocks = fencedBlocks(in: markdown)
        let normalizedTargetLang = normalizedLanguage(targetLanguage)
        let exactMatches = blocks.filter {
            normalizedLanguage($0.language) == normalizedTargetLang
                && trimTrailingNewline($0.body) == trimTrailingNewline(targetCode)
        }
        if exactMatches.count == 1 {
            return exactMatches[0].index
        }
        if occurrenceIndex < exactMatches.count {
            return exactMatches[occurrenceIndex].index
        }
        let bodyMatches = blocks.filter {
            trimTrailingNewline($0.body) == trimTrailingNewline(targetCode)
        }
        if bodyMatches.count == 1 {
            return bodyMatches[0].index
        }
        if occurrenceIndex < bodyMatches.count {
            return bodyMatches[occurrenceIndex].index
        }
        return nil
    }

    static func fencedBlocks(in markdown: String) -> [FencedBlock] {
        let nsText = markdown as NSString
        let totalLength = nsText.length
        guard totalLength > 0 else { return [] }

        var blocks: [FencedBlock] = []
        var activeFence: (char: Character, length: Int, index: Int, startLocation: Int, language: String, lines: [String])?
        var nextIndex = 0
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
            let lineRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let lineText = nsText.substring(with: lineRange)

            if var current = activeFence {
                if isClosingFence(lineText, char: current.char, minLength: current.length) {
                    let utf16Range = NSRange(
                        location: current.startLocation,
                        length: max(0, contentsEnd - current.startLocation),
                    )
                    blocks.append(
                        FencedBlock(
                            index: current.index,
                            language: current.language,
                            body: current.lines.joined(separator: "\n"),
                            utf16Range: utf16Range,
                        ),
                    )
                    activeFence = nil
                } else {
                    current.lines.append(lineText)
                    activeFence = current
                }
            } else if let opening = parseOpeningFence(lineText) {
                let info = String(lineText.dropFirst(opening.prefix.count))
                let parsedInfo = parseInfoString(info)
                activeFence = (
                    char: opening.char,
                    length: opening.length,
                    index: nextIndex,
                    startLocation: lineStart,
                    language: parsedInfo.language,
                    lines: [],
                )
                nextIndex += 1
            }

            if lineEnd <= cursor {
                break
            }
            cursor = lineEnd
        }

        if let current = activeFence {
            let utf16Range = NSRange(
                location: current.startLocation,
                length: max(0, totalLength - current.startLocation),
            )
            blocks.append(
                FencedBlock(
                    index: current.index,
                    language: current.language,
                    body: current.lines.joined(separator: "\n"),
                    utf16Range: utf16Range,
                ),
            )
        }
        return blocks
    }

    private static func normalizedLanguage(_ language: String?) -> String {
        (language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func trimTrailingNewline(_ text: String) -> String {
        var result = text
        while result.last == "\n" || result.last == "\r" {
            result.removeLast()
        }
        return result
    }

    // MARK: - Private Fence Scanners

    private struct ParsedInfoString {
        let leadingWhitespace: String
        let language: String
        let trailingMetadata: String
    }

    private static func parseInfoString(_ info: String) -> ParsedInfoString {
        let wsEnd = info.firstIndex(where: { $0 != " " && $0 != "\t" }) ?? info.endIndex
        let leadingWhitespace = String(info[..<wsEnd])
        let remainder = info[wsEnd...]
        guard !remainder.isEmpty else {
            return ParsedInfoString(leadingWhitespace: "", language: "", trailingMetadata: "")
        }

        let tokenEnd = remainder.firstIndex(where: { $0 == " " || $0 == "\t" }) ?? remainder.endIndex
        let firstToken = String(remainder[..<tokenEnd])
        let trailing = String(remainder[tokenEnd...])

        // If the first token is already a key=value or brace attribute (e.g. `title="foo.swift"`),
        // treat the block as having no language tag and preserve the entire attribute tail.
        if firstToken.contains("=") || firstToken.hasPrefix("{") {
            let separator = leadingWhitespace.isEmpty ? " " : leadingWhitespace
            let preserved = "\(separator)\(remainder)"
            return ParsedInfoString(leadingWhitespace: "", language: "", trailingMetadata: preserved)
        }

        let cleanTrailing = trailing.trimmingCharacters(in: .whitespaces).isEmpty ? "" : trailing
        return ParsedInfoString(
            leadingWhitespace: leadingWhitespace,
            language: firstToken,
            trailingMetadata: cleanTrailing,
        )
    }

    private struct OpeningFence {
        let prefix: String
        let char: Character
        let length: Int
    }

    private static func parseOpeningFence(_ line: String) -> OpeningFence? {
        var leadingCount = 0
        var index = line.startIndex
        while leadingCount < 3, index < line.endIndex, line[index] == " " {
            leadingCount += 1
            index = line.index(after: index)
        }

        guard index < line.endIndex else { return nil }
        let fenceChar = line[index]
        guard fenceChar == "`" || fenceChar == "~" else { return nil }

        var fenceEnd = index
        var fenceLength = 0
        while fenceEnd < line.endIndex, line[fenceEnd] == fenceChar {
            fenceLength += 1
            fenceEnd = line.index(after: fenceEnd)
        }
        guard fenceLength >= 3 else { return nil }

        if fenceChar == "`", line[fenceEnd...].contains("`") {
            return nil
        }

        return OpeningFence(
            prefix: String(line[..<fenceEnd]),
            char: fenceChar,
            length: fenceLength,
        )
    }

    private static func isClosingFence(_ line: String, char: Character, minLength: Int) -> Bool {
        var leadingCount = 0
        var index = line.startIndex
        while leadingCount < 3, index < line.endIndex, line[index] == " " {
            leadingCount += 1
            index = line.index(after: index)
        }

        var fenceLength = 0
        while index < line.endIndex, line[index] == char {
            fenceLength += 1
            index = line.index(after: index)
        }
        guard fenceLength >= minLength else { return false }

        return line[index...].allSatisfy { $0 == " " || $0 == "\t" }
    }
}
