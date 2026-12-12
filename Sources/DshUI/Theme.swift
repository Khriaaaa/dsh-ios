import SwiftUI
import DshKit

/// Design tokens for the chat surface.
///
/// Deliberately plain and quiet: the assistant's answer is the only thing with weight on screen,
/// so bubbles, dividers and chrome stay out of the way — the same restraint OpenMinis's chat uses.
public enum Theme {
    // Spacing: a 4pt grid, three steps that matter.
    public static let tight: CGFloat = 8
    public static let normal: CGFloat = 12
    public static let loose: CGFloat = 20
    public static let gutter: CGFloat = 16

    // Corners
    public static let bubbleRadius: CGFloat = 20
    public static let cardRadius: CGFloat = 14

    // Type: body 16, secondary 13, mono 12.5
    public static let body = Font.system(size: 16, weight: .regular)
    public static let bodyEmphasis = Font.system(size: 16, weight: .semibold)
    public static let caption = Font.system(size: 13, weight: .regular)
    public static let mono = Font.system(size: 12.5, design: .monospaced)

    // Colour: system-adaptive so dark mode needs no extra table.
    public static var surface: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    public static var canvas: Color { Color(uiColor: .systemGroupedBackground) }
    public static var bubble: Color { Color.accentColor.opacity(0.12) }
    public static var hairline: Color { Color(uiColor: .separator).opacity(0.5) }
    public static var secondaryText: Color { Color(uiColor: .secondaryLabel) }
    public static var tertiaryText: Color { Color(uiColor: .tertiaryLabel) }

    // Tool cards are the one place a symbol earns colour.
    public static func toolTint(_ tool: ToolCall) -> Color {
        switch tool.status {
        case .running: return .orange
        case .succeeded: return .green
        case .failed: return .red
        }
    }
}
