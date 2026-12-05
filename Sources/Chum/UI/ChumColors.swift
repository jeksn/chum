import SwiftUI

/// The Chum landing-page palette — Tailwind's default blue. `chumBlue`
/// (blue-400, #60A5FA) survives in the landing page and a couple of
/// illustrative spots (Settings' command preview); the **launcher chrome no
/// longer uses blue**: selection/hover/focus are neutral (white-on-dark,
/// ink-on-light), which is the Raycast look — one color family, quiet until
/// something is actually selected.
extension Color {
    static let chumBlue = Color(red: 0.376, green: 0.647, blue: 0.980) // #60A5FA
    static let chumBlueDark = Color(red: 0.231, green: 0.510, blue: 0.965) // #3B82F6
    static let chumBlueBright = Color(red: 0.576, green: 0.773, blue: 0.992) // #93C5FD

    /// Selected row / tab fill: `primary` is white on dark surfaces and ink on
    /// light ones, so one constant works in both appearances.
    static let chumSelection = Color.primary.opacity(0.14)
    /// Hover fill: a barely-there neutral, one step above transparent.
    static let chumHover = Color.primary.opacity(0.06)
    /// Focus ring / engaged control outline.
    static let chumFocus = Color.primary.opacity(0.32)
}
