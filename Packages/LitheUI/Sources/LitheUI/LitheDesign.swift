import AppKit
import SwiftUI

/// Lithe's visual language.
///
/// Four rules:
///
/// 1. **The panel is a remote, the window is settings.** What gets touched
///    several times a day sits in the panel as a slider or a switch; what gets
///    set once lives in the window, on a card. Nothing has a copy in both.
/// 2. **Glass is a layer, not a colour.** The window floats on the desktop, the
///    sidebar and the cards float in the window, the panel's bubbles and
///    sliders float in the panel — and that is every layer there is. Text and
///    values sit on glass, never in a glass of their own. All of it goes
///    through `LitheGlass`: Liquid Glass on macOS 26, materials before it.
/// 3. **Colour says state, not subject.** Something that is on fills with the
///    system accent. Orange is a warning, red is an error or a muted microphone.
///    A card's own mark takes the accent so the eye finds the heading; every
///    other icon is monochrome.
/// 4. **One scale, one control per kind of choice.** Spacings, sizes and type
///    come from here; a literal number in a view is a mistake, not a decision.
///    On/off is a switch everywhere, two to four options are a capsule segment,
///    more are a menu.
public enum LitheDesign {

    public static let panelWidth: CGFloat = 340

    // Spacing.
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 28

    /// The thinnest line drawn: separators and glass rims.
    public static let hairline: CGFloat = 0.5

    // Corners. Each layer is rounder than what sits inside it.
    public static let controlRadius: CGFloat = 8
    public static let groupRadius: CGFloat = 10
    public static let tileRadius: CGFloat = 16
    public static let cardRadius: CGFloat = 20
    public static let sidebarRadius: CGFloat = 22
    public static let panelRadius: CGFloat = 24
    public static let windowRadius: CGFloat = 26

    // Controls.
    /// The height a slider occupies in a row; the knob is centred in it.
    public static let sliderHeight: CGFloat = 22
    /// The window slider's track, plain and with zones.
    public static let trackHeight: CGFloat = 6
    public static let zoneTrackHeight: CGFloat = 10
    /// The spacing of the hatching that marks a zone.
    public static let hatchGap: CGFloat = 5
    public static let knobWidth: CGFloat = 30
    public static let knobHeight: CGFloat = 20
    /// The panel's capsule slider, which is all track.
    public static let capsuleHeight: CGFloat = 40
    /// Where a slider's track starts and ends inside its row: the icon and the
    /// read-out on either side. Lines that sit under a slider indent by these so
    /// they line up with the track rather than with the icon.
    public static let sliderLeading: CGFloat = 32
    public static let sliderTrailing: CGFloat = 52
    /// The icon and read-out columns beside a slider.
    public static let iconColumn: CGFloat = 20
    public static let valueColumn: CGFloat = 40
    /// The round face of a quick switch in the panel.
    public static let bubbleSize: CGFloat = 46
    /// The panel's round buttons and the badge that sits on a bubble.
    public static let roundButtonSize: CGFloat = 30
    public static let markSize: CGFloat = 18
    /// An icon drawn as an image rather than set as text, at body size.
    public static let symbolSize: CGFloat = 14
    /// Capsule segments: the panel's, and the window's display chooser.
    public static let segmentHeight: CGFloat = 32
    /// The channel a segment's lens slides in, around the lens.
    public static let segmentInset: CGFloat = 3
    public static let selectorHeight: CGFloat = 40
    /// A chip under a panel slider: the output device, a headset.
    public static let chipHeight: CGFloat = 24
    /// A setting row and a sidebar row.
    public static let rowHeight: CGFloat = 40
    public static let navRowHeight: CGFloat = 32
    public static let fieldHeight: CGFloat = 30
    /// The value of a stepper, wide enough for "100%".
    public static let stepperValueWidth: CGFloat = 52
    /// A placement tile on the Desktop page.
    public static let tileMinWidth: CGFloat = 96
    /// The standalone "keep this display change?" prompt, and its countdown.
    public static let promptWidth: CGFloat = 360
    public static let ringSize: CGFloat = 64
    /// The indicator shown for a key press while the panel is closed.
    public static let hudWidth: CGFloat = 300
    public static let hudHeight: CGFloat = 64
    /// The brightness schedule's day, columns only.
    public static let dayChartHeight: CGFloat = 80
    /// The picture of the trackpad on the Desktop page.
    public static let trackpadHeight: CGFloat = 140
    /// The little MacBook that shows what the trackpad edges do.
    public static let tourWidth: CGFloat = 320
    public static let tourDisplayHeight: CGFloat = 184
    public static let tourKeyboardHeight: CGFloat = 62
    public static let tourSoundWidth: CGFloat = 60
    /// The welcome window.
    public static let welcomeWidth: CGFloat = 520
    /// The Upkeep tool open under its tiles, and the DPI log: fixed heights
    /// that scroll inside, so the page around them can scroll too.
    public static let modeHeight: CGFloat = 460
    public static let logHeight: CGFloat = 220
    /// What sits above the Upkeep tool: title, summary card and tiles.
    public static let upkeepHeadHeight: CGFloat = 400
    /// An Upkeep tile when four share a row.
    public static let tileWideWidth: CGFloat = 170
    /// A name column beside a control, as in the volume mixer.
    public static let labelColumn: CGFloat = 150
    /// The command palette: its width, its search line, and how tall the
    /// result list grows before it scrolls.
    public static let paletteWidth: CGFloat = 560
    public static let paletteFieldHeight: CGFloat = 54
    public static let paletteListHeight: CGFloat = 320
    /// An app icon in a list.
    public static let appIconSize: CGFloat = 26

    // Window.
    public static let sidebarWidth: CGFloat = 220
    /// The gap between the window's edge and the floating sidebar.
    public static let sidebarMargin: CGFloat = 10
    /// The strip the traffic lights live in: a unified title bar, as tall as
    /// one with a toolbar.
    public static let titlebarHeight: CGFloat = 52
    public static let windowMinWidth: CGFloat = 760
    public static let windowMinHeight: CGFloat = 540
    public static let windowDefaultWidth: CGFloat = 1080
    public static let windowDefaultHeight: CGFloat = 760
    /// Pages stop growing here and centre, as a reading column does.
    public static let pageMaxWidth: CGFloat = 980
    /// Left and right edge of a window page.
    public static let pageInset: CGFloat = 28
    /// Below this a card column is too narrow to read, and the page becomes
    /// one column.
    public static let cardColumnMin: CGFloat = 300

    // Type.
    public static let captionFont = Font.system(size: 11)
    public static let smallFont = Font.system(size: 12)
    public static let bodyFont = Font.system(size: 13)
    public static let headingFont = Font.system(size: 13, weight: .semibold)
    public static let titleFont = Font.system(size: 15, weight: .semibold)
    public static let bigFont = Font.system(size: 22, weight: .bold)
    public static let pageFont = Font.system(size: 28, weight: .bold)

    // Symbols.
    public static let symbolFont = Font.system(size: 13, weight: .medium)
    public static let navSymbolFont = Font.system(size: 15, weight: .regular)
    public static let bubbleSymbolFont = Font.system(size: 18, weight: .medium)
    public static let markFont = Font.system(size: 9, weight: .bold)

    /// Short enough not to be in the way, long enough to be seen. Nil with
    /// Reduce Motion on: the change still happens, nothing moves.
    public static var motion: Animation? {
        reducesMotion ? nil : .easeOut(duration: 0.18)
    }
    /// For things that move under the pointer: the lens, a reordered bubble.
    public static var spring: Animation? {
        reducesMotion ? nil : .spring(response: 0.42, dampingFraction: 0.8)
    }

    private static var reducesMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The quiet fill behind wells: a slider's track, a segment's channel. A
    /// wash of the text colour, not a material, so it reads the same on any
    /// glass — and a darker one with Increase Contrast on, where a hint of a
    /// track is not enough.
    public static let wash = textWash(0.07, highContrast: 0.2)
    /// The lines that mark a zone on a track.
    public static let hatch = textWash(0.3, highContrast: 0.6)

    private static func textWash(_ alpha: CGFloat, highContrast: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let looks: [NSAppearance.Name] = [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ]
            let look = appearance.bestMatch(from: looks) ?? .aqua
            let isDark = look == .darkAqua || look == .accessibilityHighContrastDarkAqua
            let isHigh = look == .accessibilityHighContrastAqua || look == .accessibilityHighContrastDarkAqua
            return (isDark ? NSColor.white : .black).withAlphaComponent(isHigh ? highContrast : alpha)
        })
    }
}

/// What a colour is allowed to mean.
public enum LitheTone: Sendable {
    case accent, ok, warn, bad, neutral

    public var color: Color {
        switch self {
        case .accent: return .accentColor
        case .ok: return .green
        case .warn: return .orange
        case .bad: return .red
        case .neutral: return .secondary
        }
    }
}
