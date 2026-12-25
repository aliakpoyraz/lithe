import AppKit
import NetworkKit
import LitheUI

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var signalSources: [DispatchSourceSignal] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        // `Lithe.app/Contents/MacOS/Lithe --dump` prints what the window server
        // currently reports and exits. Useful when a display misbehaves and you
        // want the mode list without clicking through the menu.
        if CommandLine.arguments.contains("--dump") {
            Diagnostics.dump()
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only: no Dock tile, no main window. LSUIElement covers the
        // Dock, this covers being launched by double-click.
        NSApp.setActivationPolicy(.accessory)

        Bypass.setLanguage(turkish: L10n.language.prefersTurkish)
        Bypass.showSettings = { LitheWindow.show(.network) }
        Bypass.start()
        // A built-in panel a previous run left off (a crash, a forced quit)
        // comes back before anything else looks at the displays.
        DetachedDisplays.shared.recoverAtLaunch()
        installSignalHandlers()
        registerHotkeys()
        MicLockService.shared.start()
        // Never prompts: the Bluetooth permission is asked for from a button.
        HeadsetService.shared.activateIfAllowed()
        VirtualDisplayService.shared.start()
        MonitorKeyService.shared.activate()
        ArrangementService.shared.activate()
        ScheduleService.shared.activate()
        TrackpadEdgeService.shared.activate()
        LidAwake.shared.recoverAtLaunch()
        UpdateService.shared.start()
        if Launch.shared.needsWelcome {
            WelcomeWindow.show()
        } else if Launch.shared.needsTrackpadTour {
            TrackpadTourWindow.show()
        }
    }

    /// `lithe://window?section=<name>` opens the window on a given page,
    /// `lithe://brightness?…` changes brightness and `lithe://dpi?…` drives the
    /// DPI engine — from Shortcuts, Raycast or a shell script, without aiming
    /// at the menu bar.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "lithe" {
            if url.host == "window" {
                let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "section" })?.value
                MainActor.assumeIsolated {
                    LitheWindow.show(raw.flatMap(LitheWindow.Section.init(name:)) ?? .displays)
                }
                continue
            }
            // `lithe://brightness?level=-20` sets the display under the pointer,
            // `lithe://brightness?reset` lifts every darkening.
            if url.host == "brightness" {
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                MainActor.assumeIsolated {
                    if items.contains(where: { $0.name == "reset" }) {
                        BrightnessService.shared.resetDimming()
                        HUDService.shared.showMessage(L10n.t("brightness.reset.done"), symbol: "sun.max.fill")
                    } else if let level = items.first(where: { $0.name == "level" })?.value.flatMap(Double.init),
                              let screen = BrightnessService.shared.setLevelUnderPointer(level) {
                        HUDService.shared.showBrightness(of: screen)
                    }
                }
                continue
            }
            Bypass.handle(url: url)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Order matters: presentation mode put the Dock and the desktop the way
        // they are, and leaving them hidden after a quit looks like a broken Mac.
        PresentationMode.shared.stop()
        TrackpadEdgeService.shared.shutdown()
        VirtualDisplayService.shared.shutdown()
        BrightnessService.shared.shutdown()
        DetachedDisplays.shared.restoreForExit()
        LidAwake.shared.prepareForQuit()
        Bypass.shutdown()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// A click on the Dock tile, which only exists while the window is open,
    /// brings the window to the front.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { LitheWindow.reopen() }
        return false
    }

    /// What each shortcut does. Installed once and kept for the life of the app;
    /// re-binding a key in the panel swaps the combination, not the handler.
    @MainActor
    private func registerHotkeys() {
        let hotkeys = HotkeyService.shared
        hotkeys.install(.commandPalette) { CommandPalette.shared.toggle() }
        hotkeys.install(.muteInput) {
            AudioService.shared.toggleInputMute()
            HUDService.shared.showMicrophone()
        }
        // The window moving is the answer; only the silence needs explaining.
        let tiles: [(HotkeyService.Action, WindowService.Slot)] = [
            (.tileLeft, .left), (.tileRight, .right), (.tileTop, .top),
            (.tileBottom, .bottom), (.tileCenter, .center), (.tileFull, .full),
        ]
        for (action, slot) in tiles {
            hotkeys.install(action) {
                if !WindowService.place(slot) { HUDService.shared.showWindowFailure() }
            }
        }
        // One sixteenth per press, the same grain as the brightness keys.
        for (action, delta) in [(HotkeyService.Action.brightnessDown, -6.25), (.brightnessUp, 6.25)] {
            hotkeys.install(action) {
                if let screen = BrightnessService.shared.step(delta) { HUDService.shared.showBrightness(of: screen) }
            }
        }
        hotkeys.install(.resetDimming) {
            BrightnessService.shared.resetDimming()
            HUDService.shared.showMessage(L10n.t("brightness.reset.done"), symbol: "sun.max.fill")
        }
        hotkeys.install(.toggleHeadset) {
            if let message = HeadsetService.shared.toggleLast() {
                HUDService.shared.showMessage(message, symbol: "headphones")
            }
        }
        // Last, being the newest: two actions on one combination go to the first
        // installed, and an update must not take a shortcut somebody set.
        hotkeys.install(.nextInput) { MonitorService.shared.switchToNextInput() }
    }

    /// Quitting from the menu runs `applicationWillTerminate`, but a `launchctl
    /// kill` or a Ctrl-C in a terminal does not — and leaving without restoring
    /// the system proxy leaves the machine pointed at a dead port with no
    /// internet, which is the one failure state the user cannot debug.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    VirtualDisplayService.shared.shutdown()
                    BrightnessService.shared.shutdown()
                    DetachedDisplays.shared.restoreForExit()
                    LidAwake.shared.prepareForQuit()
                    Bypass.shutdown()
                }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
