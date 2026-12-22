import SwiftUI
import LitheUI

/// The name of a display and what it is to the arrangement.
struct DisplayHeader: View {

    @Environment(DisplayCenter.self) private var center
    let screen: ScreenInfo

    var body: some View {
        HStack(spacing: LitheDesign.s) {
            Image(systemName: screen.isBuiltIn ? "laptopcomputer" : "display")
                .foregroundStyle(.secondary)
            Text(screen.name)
                .font(LitheDesign.headingFont)
                .foregroundStyle(.primary)
                .lineLimit(1)
            if screen.isMain { LitheBadge(L10n.t("display.badge.main")) }
            if screen.isMirrored { LitheBadge(L10n.t("display.badge.mirrored"), tone: .warn) }
            // Says out loud when the active timing is one macOS synthesized
            // rather than one the monitor advertises.
            if let mode = center.currentMode(for: screen), !mode.isNativeTiming {
                LitheBadge(L10n.t("display.badge.derived"), tone: .warn)
                    .help(L10n.t("display.badge.derived.help"))
            }
            Spacer(minLength: 0)
        }
    }
}

/// What a display is to the arrangement, as badges beside its name.
struct DisplayBadges: View {

    @Environment(DisplayCenter.self) private var center
    let screen: ScreenInfo

    var body: some View {
        HStack(spacing: LitheDesign.xs) {
            if screen.isMain { LitheBadge(L10n.t("display.badge.main")) }
            if screen.isMirrored { LitheBadge(L10n.t("display.badge.mirrored"), tone: .warn) }
            if let mode = center.currentMode(for: screen), !mode.isNativeTiming {
                LitheBadge(L10n.t("display.badge.derived"), tone: .warn)
                    .help(L10n.t("display.badge.derived.help"))
            }
        }
    }
}

/// Everything that can be set on one display, one setting per row.
///
/// A group rather than a stack, so the rows land as separate lines whether the
/// parent is a form in the window or a padded column in the panel.
struct DisplayRows: View {

    let screen: ScreenInfo
    /// The panel already carries brightness on its front page.
    var includesBrightness = true

    var body: some View {
        Group {
            ModePickerView(screen: screen)
            ScaleToggleView(screen: screen)
            LinkRow(screen: screen)
            if includesBrightness {
                TitledSlider(L10n.t("ddc.brightness")) {
                    BrightnessSlider(screen: screen)
                }
                BrightnessNote(screen: screen)
            }
            ContrastRow(screen: screen, titled: includesBrightness)
        }
    }
}

/// A slider with its name in front, for forms where the icon alone is not
/// enough.
struct TitledSlider<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: LitheDesign.m) {
            Text(title)
                .font(LitheDesign.bodyFont)
                .frame(minWidth: LitheDesign.valueColumn * 2, alignment: .leading)
            content
        }
        .frame(minHeight: LitheDesign.rowHeight)
    }
}

// MARK: - Brightness

/// One display's brightness on Lithe's single scale: backlight above zero,
/// darkening below it, and on a display with HDR headroom a lift past 100.
struct BrightnessSlider: View {

    let screen: ScreenInfo
    /// The window's track or the panel's capsule.
    var style: LitheSlider.Style = .track
    /// The icon and read-out beside the track; off where a card already shows
    /// the level as a big number.
    var showsChrome = true
    var disclosure: LitheSlider.Disclosure?
    private let brightness = BrightnessService.shared

    var body: some View {
        let range = brightness.range(for: screen)
        let level = brightness.level(for: screen)
        LitheSlider(
            value: Binding(
                get: { brightness.level(for: screen) ?? 0 },
                set: { brightness.setLevel($0, for: screen) }
            ),
            in: range,
            zero: range.lowerBound < 0 ? 0 : nil,
            ceiling: range.upperBound > 100 ? 100 : nil,
            symbol: showsChrome ? symbol(level ?? 0) : nil,
            label: L10n.t("ddc.brightness"),
            valueText: brightness.label(for: screen),
            isEnabled: level != nil,
            style: style,
            showsValue: showsChrome,
            disclosure: disclosure
        )
    }

    private func symbol(_ level: Double) -> String {
        if level < 0 { return "moon.fill" }
        if level > 100 { return "sun.max.circle.fill" }
        return "sun.max.fill"
    }
}

/// The line under the slider, present only when there is something to say:
/// that the picture is being darkened or lifted, that a lift ended on its own,
/// that a monitor went quiet, or that this display has no backlight control and
/// darkening is all there is.
struct BrightnessNote: View {

    let screen: ScreenInfo
    private let brightness = BrightnessService.shared

    var body: some View {
        if brightness.blind.contains(screen.uuid), brightness.unanswered.contains(screen.uuid) {
            line("brightness.blind", action: "brightness.blind.stop") { brightness.setBlind(false, for: screen) }
        } else if brightness.unanswered.contains(screen.uuid) {
            line("brightness.unanswered")
        } else if brightness.backend(for: screen) == .software {
            // Only a monitor on a cable can be asked anyway.
            if screen.supportsDDC, DDCService.shared.isSupported {
                line("brightness.noAnswer", action: "brightness.blind.try") { brightness.setBlind(true, for: screen) }
            } else {
                line("brightness.softwareOnly")
            }
        } else if let level = brightness.level(for: screen), level < 0 {
            HStack(spacing: LitheDesign.s) {
                Text(L10n.t("brightness.extra", Int((level / BrightnessService.lowest * 100).rounded())))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(L10n.t("brightness.lift")) { brightness.setLevel(0, for: screen) }
                    .buttonStyle(.borderless)
                    .font(LitheDesign.captionFont)
            }
        } else {
            XDRBoostNote(screen: screen)
        }
    }

    private func line(_ key: String, action: String? = nil, _ perform: @escaping () -> Void = {}) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: LitheDesign.s) {
            Text(L10n.t(key))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                Spacer(minLength: 0)
                Button(L10n.t(action), action: perform)
                    .buttonStyle(.borderless)
                    .fixedSize()
            }
        }
        .font(LitheDesign.captionFont)
    }
}

// MARK: - Contrast

/// Hardware contrast over DDC. Absent, not disabled, on a display that does not
/// answer: a dead slider explains nothing.
struct ContrastRow: View {

    let screen: ScreenInfo
    let titled: Bool

    @State private var contrast: Double?
    @State private var writeTask: Task<Void, Never>?

    var body: some View {
        Group {
            if contrast != nil {
                if titled {
                    TitledSlider(L10n.t("ddc.contrast")) { slider }
                } else {
                    slider
                }
            }
        }
        .task(id: screen.displayID) {
            guard screen.supportsDDC, DDCService.shared.isSupported else { return }
            contrast = await DDCService.shared.read(.contrast, from: screen.displayID)
                .map { Double($0.percent) }
        }
        .onDisappear { writeTask?.cancel() }
    }

    private var slider: some View {
        LitheSlider(
            value: Binding(
                get: { contrast ?? 0 },
                set: { contrast = $0; schedule($0) }
            ),
            in: 0...100,
            symbol: "circle.lefthalf.filled",
            label: L10n.t("ddc.contrast"),
            valueText: "\(Int(contrast ?? 0))"
        )
    }

    /// One write per quiet 80 ms; DDC drops a stream that arrives per frame.
    private func schedule(_ value: Double) {
        writeTask?.cancel()
        let displayID = screen.displayID
        writeTask = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            await DDCService.shared.write(.contrast, percent: Int(value), to: displayID)
        }
    }
}
