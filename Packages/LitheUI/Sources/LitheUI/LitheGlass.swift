import AppKit
import SwiftUI

// The one file that knows which macOS draws real Liquid Glass.
//
// Every surface in Lithe — the window, the sidebar, a card, a panel bubble —
// asks for glass through these few calls and never checks the system version
// itself. On macOS 26 and later they are the system's own glass; on 14 to 25
// the same shapes are filled with the nearest material, so the layout is one
// layout everywhere and only the rendering differs.
//
// It is also the one file that knows about Reduce Transparency and Increase
// Contrast. With the first on, every surface is a solid fill; with the second,
// every edge is drawn.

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
    ///
    /// `LITHE_PLAIN_MATERIAL=1` in the environment turns it off, so the look of
    /// macOS 14 to 25 can be checked on a newer system.
    public static let isLiquid: Bool = {
        guard #available(macOS 26, *) else { return false }
        return ProcessInfo.processInfo.environment["LITHE_PLAIN_MATERIAL"] == nil
    }()

    static var reducesTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    /// The window's own backdrop, holding `content`.
    ///
    /// The window is clear and this view is the slab: the desktop shows through
    /// it, softened. Real glass on macOS 26; before that a behind-window
    /// material, the closest the older system has.
    @MainActor
    public static func backdrop(holding content: NSView, cornerRadius: CGFloat) -> NSView {
        if reducesTransparency {
            let solid = LitheSolidView()
            solid.wantsLayer = true
            solid.layer?.cornerRadius = cornerRadius
            solid.layer?.masksToBounds = true
            fill(solid, with: content)
            return solid
        }
        if #available(macOS 26, *), isLiquid {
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
        fill(material, with: content)
        return material
    }

    @MainActor
    private static func fill(_ view: NSView, with content: NSView) {
        content.frame = view.bounds
        content.autoresizingMask = [.width, .height]
        view.addSubview(content)
    }
}

/// The window's backdrop with Reduce Transparency on.
private final class LitheSolidView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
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
    private var optionsObserver: (any NSObjectProtocol)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        follow()
        guard observation == nil else { return }
        observation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.follow() }
        }
        // A window that is already open follows the accessibility switches too.
        optionsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.follow() }
        }
    }

    private func follow() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if LitheGlass.reducesTransparency {
            tintColor = .windowBackgroundColor
            return
        }
        tintColor = dark
            ? NSColor.black.withAlphaComponent(LitheGlass.darkTint)
            : NSColor.white.withAlphaComponent(LitheGlass.lightTint)
    }
}

extension View {

    /// Puts this view on glass of the given shape.
    public func litheGlass<S: Shape>(
        _ shape: S,
        role: LitheGlassRole = .surface,
        interactive: Bool = false
    ) -> some View {
        modifier(LitheGlassModifier(shape: shape, role: role, interactive: interactive))
    }

    /// Lets glass with the same `id` morph from one place to the next.
    @ViewBuilder
    public func litheGlassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(macOS 26, *), LitheGlass.isLiquid {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    /// A push button in the glass language: `prominent` for the one action a
    /// view is about.
    @ViewBuilder
    public func litheButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26, *), LitheGlass.isLiquid {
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
        if LitheGlass.reducesTransparency {
            background(Color(nsColor: .windowBackgroundColor))
        } else if #available(macOS 26, *), LitheGlass.isLiquid {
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
        if #available(macOS 26, *), LitheGlass.isLiquid {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Which rendering a piece of glass gets here.
private struct LitheGlassModifier<S: Shape>: ViewModifier {

    let shape: S
    let role: LitheGlassRole
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background { LitheGlassSolid(shape: shape, role: role) }
        } else if #available(macOS 26, *), LitheGlass.isLiquid {
            liquid(content)
                .overlay {
                    if contrast == .increased { shape.stroke(LitheGlassEdge.strong, lineWidth: 1) }
                }
        } else {
            content.background { LitheGlassFallback(shape: shape, role: role) }
        }
    }

    @available(macOS 26, *)
    @ViewBuilder
    private func liquid(_ content: Content) -> some View {
        switch role {
        case .tinted(let color):
            // On is a solid colour on its glass: a tint alone let a red
            // wallpaper through so strongly that on and off bubbles were
            // the same red.
            content.background(color, in: shape)
                .glassEffect(.regular.interactive(interactive), in: shape)
        case .control:
            // Pulled towards grey so the desktop's colour does not read
            // as a state.
            content.glassEffect(.regular.tint(LitheGlass.neutralTint).interactive(interactive), in: shape)
        case .surface, .lens:
            content.glassEffect(.regular.interactive(interactive), in: shape)
        }
    }
}

private enum LitheGlassEdge {
    static let strong = Color.primary.opacity(0.55)
    static let plain = Color.primary.opacity(0.18)
}

/// Reduce Transparency: nothing shows through. Each layer is told from the one
/// under it by its own fill and an edge.
private struct LitheGlassSolid<S: Shape>: View {

    let shape: S
    let role: LitheGlassRole

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        shape.fill(fill)
            .overlay(shape.stroke(contrast == .increased ? LitheGlassEdge.strong : LitheGlassEdge.plain, lineWidth: LitheDesign.hairline * 2))
    }

    private var fill: AnyShapeStyle {
        switch role {
        case .surface, .lens: return AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
        case .control: return AnyShapeStyle(Color(nsColor: .controlColor))
        case .tinted(let color): return AnyShapeStyle(color)
        }
    }
}

/// The macOS 14–25 stand-in: a material in the same shape, with a hairline
/// so the edge reads the way the glass rim does.
private struct LitheGlassFallback<S: Shape>: View {

    let shape: S
    let role: LitheGlassRole

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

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
        if contrast == .increased { return LitheGlassEdge.strong }
        return colorScheme == .dark ? .white.opacity(0.14) : .white.opacity(0.6)
    }
}
