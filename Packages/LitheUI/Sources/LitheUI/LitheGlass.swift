import AppKit
import SwiftUI

// The one file that knows which macOS draws real Liquid Glass.
//
// Every surface in Lithe — the window, the sidebar, a card, a panel bubble —
// asks for glass through these few calls and never checks the system version
// itself. On macOS 26 and later they are the system's own glass; on 14 to 25
// the same shapes are filled with the nearest material, so the layout is one
// layout everywhere and only the rendering differs.

/// What a piece of glass is for, which decides how it falls back.
public enum LitheGlassRole: Sendable {
    /// A surface content sits on: a card, the sidebar.
    case surface
    /// Something pressed: a bubble, a round button, a chip.
    case control
    /// The selection that slides between options.
    case lens
    /// A control that is on, tinted with what it means.
    case tinted(Color)
}

public enum LitheGlass {

    /// The grey a control's glass leans to, so it never takes the
    /// wallpaper's colour for its own.
    static let neutralTint = Color(white: 0.5, opacity: 0.22)

    /// How much of the appearance's own colour the window slab takes on.
    static let lightTint: CGFloat = 0.45
    static let darkTint: CGFloat = 0.4

    /// Whether the system draws Liquid Glass here.
    public static var isLiquid: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// The window's own backdrop, holding `content`.
    ///
    /// The window is clear and this view is the slab: the desktop shows through
    /// it, softened. Real glass on macOS 26; before that a behind-window
    /// material, the closest the older system has.
    @MainActor
    public static func backdrop(holding content: NSView, cornerRadius: CGFloat) -> NSView {
        if #available(macOS 26, *) {
            let glass = LitheSlabView()
            glass.cornerRadius = cornerRadius
            glass.style = .regular
            glass.contentView = content
            return glass
        }
        let material = NSVisualEffectView()
        material.material = .underWindowBackground
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = cornerRadius
        material.layer?.masksToBounds = true
        content.frame = material.bounds
        content.autoresizingMask = [.width, .height]
        material.addSubview(content)
        return material
    }
}

/// The window's slab of glass.
///
/// Left to itself, glass over the desktop takes its light or dark from
/// whatever is behind the window: a dark video turned the text white while
/// the Mac was in light mode, and a bright page behind made that white text
/// unreadable. So the slab follows the system's appearance instead, and a
/// tint in that appearance's own colour keeps the desktop softened enough to
/// read on — frosted, still showing through.
@available(macOS 26, *)
private final class LitheSlabView: NSGlassEffectView {

    private var observation: NSKeyValueObservation?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        follow()
        guard observation == nil else { return }
        observation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.follow() }
        }
    }

    private func follow() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        tintColor = dark
            ? NSColor.black.withAlphaComponent(LitheGlass.darkTint)
            : NSColor.white.withAlphaComponent(LitheGlass.lightTint)
    }
}

extension View {

    /// Puts this view on glass of the given shape.
    @ViewBuilder
    public func litheGlass<S: Shape>(
        _ shape: S,
        role: LitheGlassRole = .surface,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26, *) {
            switch role {
            case .tinted(let color):
                // On is a solid colour on its glass: a tint alone let a red
                // wallpaper through so strongly that on and off bubbles were
                // the same red.
                background(color, in: shape)
                    .glassEffect(.regular.interactive(interactive), in: shape)
            case .control:
                // Pulled towards grey so the desktop's colour does not read
                // as a state.
                glassEffect(.regular.tint(LitheGlass.neutralTint).interactive(interactive), in: shape)
            case .surface, .lens:
                glassEffect(.regular.interactive(interactive), in: shape)
            }
        } else {
            background { LitheGlassFallback(shape: shape, role: role) }
        }
    }

    /// Lets glass with the same `id` morph from one place to the next.
    @ViewBuilder
    public func litheGlassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(macOS 26, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    /// A push button in the glass language: `prominent` for the one action a
    /// view is about.
    @ViewBuilder
    public func litheButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
}

extension View {
    /// The menu bar panel's own surface. From macOS 26 the system draws the
    /// panel as glass already, and a second layer under the content would only
    /// cloud it; before that the panel needs a material of its own to stay
    /// legible over whatever is on screen behind it.
    @ViewBuilder
    public func lithePanelSurface() -> some View {
        if #available(macOS 26, *) {
            self
        } else {
            background(.thickMaterial)
        }
    }
}

/// Groups glass so neighbouring pieces render together and can merge.
public struct LitheGlassContainer<Content: View>: View {

    private let spacing: CGFloat?
    private let content: Content

    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// The macOS 14–25 stand-in: a material in the same shape, with a hairline
/// so the edge reads the way the glass rim does.
private struct LitheGlassFallback<S: Shape>: View {

    let shape: S
    let role: LitheGlassRole

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch role {
        case .surface:
            shape.fill(.regularMaterial)
                .overlay(shape.stroke(rim, lineWidth: LitheDesign.hairline))
        case .control:
            shape.fill(.thinMaterial)
                .overlay(shape.stroke(rim, lineWidth: LitheDesign.hairline))
        case .lens:
            shape.fill(.thickMaterial)
                .shadow(color: .black.opacity(0.12), radius: LitheDesign.xs / 2, y: LitheDesign.hairline)
        case .tinted(let color):
            shape.fill(color)
        }
    }

    private var rim: Color {
        colorScheme == .dark ? .white.opacity(0.14) : .white.opacity(0.6)
    }
}
