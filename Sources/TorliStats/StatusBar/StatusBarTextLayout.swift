import AppKit
import CoreText

/// Native status buttons must receive bounded, tab-free lines. Their compact
/// cell layout does not honor the tab sizing used by a full text container.
enum StatusBarTextLayout {
    struct Column {
        let top: NSAttributedString
        let bottom: NSAttributedString
        let topPadding: CGFloat
        let bottomPadding: CGFloat

        init(top: NSAttributedString, bottom: NSAttributedString) {
            let difference = width(top) - width(bottom)
            topPadding = max(0, -difference)
            bottomPadding = max(0, difference)
            self.top = Self.normalized(top)
            self.bottom = Self.normalized(bottom)
        }

        private static func normalized(_ cell: NSAttributedString) -> NSAttributedString {
            let result = NSMutableAttributedString(attributedString: cell)
            cell.enumerateAttribute(.kern, in: NSRange(location: 0, length: cell.length)) { value, range, _ in
                if value == nil { result.addAttribute(.kern, value: 0.0, range: range) }
            }
            return result
        }
    }

    static func title(
        top: [NSAttributedString],
        bottom: [NSAttributedString],
        attributes: [NSAttributedString.Key: Any],
        gap: CGFloat,
        leadingInset: CGFloat
    ) -> NSAttributedString {
        guard !top.isEmpty, top.count == bottom.count else { return NSAttributedString() }
        return title(columns: zip(top, bottom).map { Column(top: $0, bottom: $1) },
                     attributes: attributes, gap: gap, leadingInset: leadingInset)
    }

    static func title(
        columns: [Column],
        attributes: [NSAttributedString.Key: Any],
        gap: CGFloat,
        leadingInset: CGFloat
    ) -> NSAttributedString {
        guard !columns.isEmpty else { return NSAttributedString() }
        let style = (attributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle
            ?? NSMutableParagraphStyle()
        style.alignment = .left
        style.baseWritingDirection = .leftToRight
        style.firstLineHeadIndent = 0
        style.headIndent = 0
        let rowAttributes = attributes.merging([.paragraphStyle: style, .kern: 0.0]) { _, new in new }
        let spaceWidth = width(NSAttributedString(string: " ", attributes: rowAttributes))
        func spacer(_ advance: CGFloat) -> NSAttributedString {
            guard advance > 0.01 else { return NSAttributedString() }
            return NSAttributedString(string: " ", attributes: rowAttributes.merging([.kern: advance - spaceWidth]) { _, new in new })
        }
        let result = NSMutableAttributedString()
        for isTop in [true, false] {
            if !isTop { result.append(NSAttributedString(string: "\n", attributes: rowAttributes)) }
            result.append(spacer(leadingInset))
            for (index, column) in columns.enumerated() {
                result.append(isTop ? column.top : column.bottom)
                let padding = isTop ? column.topPadding : column.bottomPadding
                result.append(spacer(padding + (index < columns.count - 1 ? gap : 0)))
            }
        }
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func width(_ text: NSAttributedString) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil))
    }
}
