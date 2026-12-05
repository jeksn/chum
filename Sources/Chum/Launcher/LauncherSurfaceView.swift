import AppKit
import ChumCore

/// The launcher panel's surface, owned by the **window** rather than SwiftUI.
///
/// The material, the dark-mode darkening, the hairline border and the corner
/// radius all live here so the panel's surface is exactly the window frame.
/// That is what makes a tool switch one motion: the window animates its frame
/// (`NSAnimationContext` in `LauncherController.resizePanelToFit`) and the
/// material moves with it. When the surface was drawn by SwiftUI, the window
/// had to be resized per animation frame to keep up, which produced clipped
/// frames, feedback loops and the collapsed/jittery switches.
final class LauncherSurfaceView: NSView {
    private let effect = NSVisualEffectView()
    private let darkening = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1

        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.translatesAutoresizingMaskIntoConstraints = false
        addSubview(effect)

        darkening.wantsLayer = true
        darkening.translatesAutoresizingMaskIntoConstraints = false
        addSubview(darkening)

        NSLayoutConstraint.activate([
            effect.leadingAnchor.constraint(equalTo: leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: trailingAnchor),
            effect.topAnchor.constraint(equalTo: topAnchor),
            effect.bottomAnchor.constraint(equalTo: bottomAnchor),
            darkening.leadingAnchor.constraint(equalTo: leadingAnchor),
            darkening.trailingAnchor.constraint(equalTo: trailingAnchor),
            darkening.topAnchor.constraint(equalTo: topAnchor),
            darkening.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Adds the SwiftUI content above the material.
    ///
    /// Autoresizing, NOT constraints: a constraint-pinned `NSHostingView`
    /// gives Auto Layout a say in the window's size, so the window resized
    /// itself to the content's intrinsic size behind the controller's back —
    /// the panel jumped to the new size in the middle of the render pass, and
    /// transient layouts (a 65pt rolling state) collapsed it. The controller
    /// is the only thing that sizes the window; the content just fills it.
    func addContentView(_ view: NSView) {
        view.autoresizingMask = [.width, .height]
        view.frame = bounds
        addSubview(view)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    /// Re-applies the appearance-dependent pieces. Called on appearance
    /// changes and on every open (the slight-transparency toggle can change
    /// while the panel is closed).
    func refresh() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        effect.material = dark ? .hudWindow : .popover
        // Neutral black only — the reverted "coal" tint read brown.
        darkening.layer?.backgroundColor = dark
            ? NSColor.black.withAlphaComponent(0.28).cgColor
            : NSColor.clear.cgColor
        layer?.borderColor = (dark
            ? NSColor.white.withAlphaComponent(0.10)
            : NSColor.black.withAlphaComponent(0.10)).cgColor
        // Slight transparency dims the MATERIAL only, so the text stays fully
        // opaque (the SwiftUI material used to be faded as a whole).
        effect.alphaValue = AppSettings.launcherSlightTransparency ? 0.85 : 1.0
    }
}
