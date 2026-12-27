import CoreGraphics

/// Splits the "add widget" buttons into lines and decides how tall the gallery is.
enum WidgetGalleryLayout {
    static let buttonHeight: CGFloat = 22
    static let spacing: CGFloat = 6
    static let verticalPadding: CGFloat = 14

    /// Indexes of the buttons in each line. A button wider than the line gets a line of its own.
    static func lines(widths: [CGFloat], available: CGFloat) -> [[Int]] {
        var lines: [[Int]] = []
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            if !lines.isEmpty, used + spacing + width <= available {
                lines[lines.count - 1].append(index)
                used += spacing + width
            } else {
                lines.append([index])
                used = width
            }
        }
        return lines
    }

    /// Height needed by `lineCount` lines, limited to `room`. At least one line is always visible.
    static func height(lineCount: Int, room: CGFloat) -> CGFloat {
        min(naturalHeight(lineCount), max(naturalHeight(1), room))
    }

    static func naturalHeight(_ lineCount: Int) -> CGFloat {
        let count = CGFloat(max(1, lineCount))
        return count * buttonHeight + (count - 1) * spacing + verticalPadding * 2
    }
}
