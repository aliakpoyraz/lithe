import AppKit
import Observation
import SwiftUI
import LitheUI

/// A short-lived indicator for things changed from the keyboard.
///
/// A shortcut used to do its work without a word: brightness moved, or the
/// microphone went off, and nothing on screen said so. macOS keeps its own
/// indicator to itself, so this is Lithe's, in the same glass: low on the
/// display the pointer is on, never in the way of a click, never in a screen
/// recording, gone after a moment.
///
/// It stays away while the panel is open: the panel is already showing the
/// value being changed.
@MainActor
@Observable
final class HUDService {

    static let shared = HUDService()

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if !isEnabled { panel?.orderOut(nil) }
        }
    }

    /// Set by the panel as it comes and goes.
    @ObservationIgnored var isPanelOpen = false

    fileprivate(set) var content = LitheHUDContent(symbol: "sun.max.fill", title: "")

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var fade: Task<Void, Never>?

    private static let enabledKey = "hud.enabled"
    private static let stay = Duration.milliseconds(1200)

    private init() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        // The backdrop is glass or solid from the moment it is made; a change
        // of the accessibility switches makes a new one.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in HUDService.shared.discardPanel() }
        }
    }

    // MARK: Showing

    /// - Parameter displayID: the display the message is about; the one under
    ///   the pointer when nil.
    /// - Parameter announces: false while a level is still being slid; see
    ///   `announceShown`.
    func show(_ content: LitheHUDContent, on displayID: CGDirectDisplayID? = nil, announces: Bool = true) {
        guard isEnabled, !isPanelOpen else { return }
        self.content = content
        let panel = panel ?? makePanel()
        self.panel = panel
        place(panel, on: displayID)

        fade?.cancel()
        panel.animator().alphaValue = 1
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        if announces { announce(content.spoken) }

        fade = Task { [weak self] in
            try? await Task.sleep(for: Self.stay)
            guard !Task.isCancelled else { return }
            await self?.fadeOut()
        }
    }

    /// Reads out what a slide ended on.
    func announceShown() {
        guard isEnabled, !isPanelOpen, panel?.isVisible == true else { return }
        announce(content.spoken)
    }

    private func fadeOut() async {
        guard let panel else { return }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            }
        }
        // Another key press during the fade has already claimed the panel.
        guard !Task.isCancelled else { return }
        panel.orderOut(nil)
    }

    private func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    // MARK: Window

    private func place(_ panel: NSPanel, on displayID: CGDirectDisplayID?) {
        let wanted = displayID.flatMap { id in
            NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }
        }
        let screen = wanted
            ?? NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(
            x: area.midX - LitheDesign.hudWidth / 2,
            y: area.minY + LitheDesign.hudHeight
        ))
    }

    private func discardPanel() {
        fade?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let size = NSSize(width: LitheDesign.hudWidth, height: LitheDesign.hudHeight)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        // Above the dimming overlay, which sits at screen-saver level.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.sharingType = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        let host = NSHostingView(rootView: HUDHost())
        host.frame.size = size
        panel.contentView = LitheGlass.backdrop(holding: host, cornerRadius: LitheDesign.panelRadius)
        panel.setContentSize(size)
        return panel
    }
}

private struct HUDHost: View {
    private let service = HUDService.shared
    var body: some View { LitheHUD(service.content) }
}

// MARK: - What it says

extension HUDService {

    func showBrightness(of screen: ScreenInfo, announces: Bool = true) {
        let service = BrightnessService.shared
        guard let level = service.level(for: screen) else { return }
        let label = service.label(for: screen)
        show(LitheHUDContent(
            symbol: level < 0 ? "moon.fill" : "sun.max.fill",
            title: screen.name,
            value: level < 0 ? L10n.t("hud.dimmed", label) : label,
            level: .init(level, in: service.range(for: screen), zero: 0)
        ), on: screen.displayID, announces: announces)
    }

    /// The Mac's own volume, whichever device it goes to.
    func showOutputVolume(announces: Bool = true) {
        let audio = AudioService.shared
        let volume = audio.volume * 100
        show(LitheHUDContent(
            symbol: volume < 0.5 ? "speaker.slash.fill" : "speaker.wave.2.fill",
            title: audio.currentOutput?.name ?? L10n.t("audio.output"),
            value: "\(Int(volume.rounded()))",
            level: .init(volume, in: 0...100)
        ), announces: announces)
    }

    func showKeyboardLight(_ level: Double, announces: Bool = true) {
        show(LitheHUDContent(
            symbol: level < 0.5 ? "light.min" : "light.max",
            title: L10n.t("trackpad.job.keyboardLight"),
            value: "\(Int(level.rounded()))",
            level: .init(level, in: 0...100)
        ), announces: announces)
    }

    /// - Parameters:
    ///   - seconds: how far this slide has gone in all.
    ///   - place: where that is in what is playing, when it is known.
    func showSeek(_ seconds: Int, forward: Bool, to place: (second: Double, of: Double)?, announces: Bool = true) {
        let skipped = L10n.t("hud.seek.seconds", seconds > 0 ? "+\(seconds)" : "\(seconds)")
        show(LitheHUDContent(
            symbol: forward ? "forward.fill" : "backward.fill",
            title: place == nil ? L10n.t(forward ? "hud.seek.forward" : "hud.seek.back") : skipped,
            value: place.map { PlaybackPosition.clock($0.second) } ?? skipped,
            level: place.map { .init($0.second, in: 0...$0.of) }
        ), announces: announces)
    }

    func showTrack(forward: Bool) {
        showMessage(
            L10n.t(forward ? "hud.track.next" : "hud.track.previous"),
            symbol: forward ? "forward.end.fill" : "backward.end.fill"
        )
    }

    func showVolume(of uuid: String) {
        let monitor = MonitorService.shared
        guard let volume = monitor.volume(of: uuid),
              let screen = DisplayCenter.shared.screens.first(where: { $0.uuid == uuid }) else { return }
        let isSilent = monitor.states[uuid]?.isSilent == true
        show(LitheHUDContent(
            symbol: isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill",
            title: screen.name,
            value: isSilent ? L10n.t("hud.muted") : "\(Int((volume * 100).rounded()))",
            level: .init(volume * 100, in: 0...100)
        ), on: screen.displayID)
    }

    func showInput(_ input: MonitorInput, insteadOf previous: MonitorInput?, on screen: ScreenInfo) {
        show(LitheHUDContent(
            symbol: "rectangle.2.swap",
            title: screen.name,
            value: L10n.t("hud.input"),
            detail: previous.map { L10n.t("hud.input.instead", $0.name, input.name) } ?? input.name
        ), on: screen.displayID)
    }

    func showMicrophone() {
        let audio = AudioService.shared
        guard let device = audio.currentInput else { return }
        show(LitheHUDContent(
            symbol: audio.isInputMuted ? "mic.slash.fill" : "mic.fill",
            title: L10n.t(audio.isInputMuted ? "home.feedback.micOff" : "home.feedback.micOn"),
            value: HotkeyService.shared.label(for: .muteInput),
            detail: device.name,
            tone: audio.isInputMuted ? .bad : .neutral
        ))
    }

    func showMessage(_ title: String, symbol: String, detail: String? = nil, tone: LitheTone = .neutral) {
        show(LitheHUDContent(symbol: symbol, title: title, detail: detail, tone: tone))
    }

    /// A window shortcut that did nothing: without the permission there is no
    /// other sign of why.
    func showWindowFailure() {
        let granted = AccessibilityAccess.shared.isGranted
        showMessage(
            L10n.t("home.feedback.windowFailed"),
            symbol: "exclamationmark.triangle.fill",
            detail: granted ? nil : L10n.t("hud.needsAccess", AccessPane.current.name),
            tone: .warn
        )
    }
}
