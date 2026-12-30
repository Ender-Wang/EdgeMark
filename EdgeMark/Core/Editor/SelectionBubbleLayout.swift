import CoreGraphics
import Foundation

struct SelectionFormattingState: Equatable, Sendable {
    var isBold = false
    var isItalic = false
    var isHighlight = false
    var isBlockquote = false
    var headingLevel = 0
}

enum SelectionBubbleLayout {
    private static let headingPrefixRegex = try! NSRegularExpression(pattern: #"^(#{1,6})[ \t]+"#)

    /// Reads block-level context (ATX heading H1–H3 and blockquote prefix) for the
    /// effective selected lines without mutating text or re-implementing inline parsing.
    static func blockContext(
        in text: String,
        selection: NSRange,
    ) -> (headingLevel: Int, isBlockquote: Bool) {
        let nsText = text as NSString
        guard selection.location != NSNotFound,
              selection.location >= 0,
              selection.length > 0,
              NSMaxRange(selection) <= nsText.length
        else {
            return (0, false)
        }

        let lineRange = effectiveLineRange(for: selection, in: nsText)
        let lines = nsText.substring(with: lineRange)
            .components(separatedBy: CharacterSet.newlines)
        let nonEmptyLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let firstLine = nonEmptyLines.first else {
            return (0, false)
        }

        let isBlockquote = nonEmptyLines.allSatisfy {
            let trimmed = $0.drop { $0 == " " || $0 == "\t" }
            return trimmed.hasPrefix(">")
        }

        var headingLevel = 0
        let nsFirstLine = firstLine as NSString
        if let match = headingPrefixRegex.firstMatch(
            in: firstLine,
            range: NSRange(location: 0, length: nsFirstLine.length),
        ) {
            let level = match.range(at: 1).length
            if (1 ... 3).contains(level) {
                headingLevel = level
            }
        }

        return (headingLevel, isBlockquote)
    }

    static func bubbleAnchorPoint(
        selectionRect: CGRect,
        fallbackBelowRect: CGRect,
        windowSize: CGSize,
        visibleBounds: CGRect,
        bubbleSize: CGSize,
        edgePadding: CGFloat = 8,
    ) -> CGPoint? {
        guard windowSize.width > 0,
              windowSize.height > 0,
              visibleBounds.width > 0,
              visibleBounds.height > 0,
              fallbackBelowRect.maxY >= visibleBounds.minY,
              selectionRect.minY <= visibleBounds.maxY
        else {
            return nil
        }

        let verticalGap: CGFloat = 8
        let halfW = bubbleSize.width / 2
        let halfH = bubbleSize.height / 2

        let clampedX: CGFloat
        if bubbleSize.width + edgePadding * 2 >= windowSize.width {
            clampedX = windowSize.width / 2
        } else {
            let minX = halfW + edgePadding
            let maxX = windowSize.width - halfW - edgePadding
            clampedX = min(max(selectionRect.midX, minX), maxX)
        }

        let topFloor = max(edgePadding, visibleBounds.minY + 4)
        let minY = min(topFloor + halfH, max(halfH, windowSize.height - halfH))
        let maxY = max(minY, windowSize.height - edgePadding - halfH)

        let preferredAboveY = selectionRect.minY - verticalGap - halfH
        let rawY = preferredAboveY - halfH >= topFloor
            ? preferredAboveY
            : fallbackBelowRect.maxY + verticalGap + halfH

        let clampedY = min(max(rawY, minY), maxY)
        return CGPoint(x: clampedX, y: clampedY)
    }

    static func clampedTooltipX(
        targetX: CGFloat,
        tooltipWidth: CGFloat,
        barWidth: CGFloat,
    ) -> CGFloat {
        guard barWidth > 0, tooltipWidth < barWidth else {
            return barWidth / 2
        }
        let halfW = tooltipWidth / 2
        return min(max(targetX, halfW), barWidth - halfW)
    }

    // MARK: - Private Helpers

    private static func effectiveLineRange(for selection: NSRange, in nsText: NSString) -> NSRange {
        var end = NSMaxRange(selection)
        while end > selection.location, isLineBreak(nsText.character(at: end - 1)) {
            end -= 1
        }
        let adjustedLength = max(1, end - selection.location)
        let clampedLength = min(adjustedLength, nsText.length - selection.location)
        return nsText.lineRange(for: NSRange(location: selection.location, length: clampedLength))
    }

    private static func isLineBreak(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D
    }
}
