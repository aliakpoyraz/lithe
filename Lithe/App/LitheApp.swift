import NetworkKit
import SwiftUI

@main
struct LitheApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var center: DisplayCenter
    @State private var scroll: ScrollService
    /// Created at launch so a lock left on comes back without opening the panel.
    private let dockLock: DockLockService
    /// Created at launch so the mouse buttons work without opening the window.
    private let mouseButtons: MouseButtonService
    /// Read here so the lid-closed badge shows without opening the panel.
    private let lid: LidAwake
    /// Mirrors the DPI engine's running state so the menu bar icon can show it.
    @StateObject private var dpi = BypassStatus()
    /// Read here so a mute from the keyboard shows up in the menu bar at once.
    private let audio: AudioService

    init() {
        // First of all: whether anything was here before is read from what the
        // next line leaves behind.
        Launch.shared.begin()
        // Before any service below reads a preference or a file: an existing
        // setup has to be in place by the time they look.
        Migration.runOnce()
        _center = State(initialValue: DisplayCenter.shared)
        _scroll = State(initialValue: ScrollService.shared)
        dockLock = DockLockService.shared
        mouseButtons = MouseButtonService.shared
        lid = LidAwake.shared
        audio = AudioService.shared
    }

    var body: some Scene {
        // One scene. The window is AppKit-owned (`LitheWindow`) because it is
        // opened from the palette, a hotkey and a `lithe://` URL — none of which
        // have a SwiftUI environment to call `openWindow` from.
        MenuBarExtra {
            RootView()
                .environment(center)
                .environment(scroll)
        } label: {
            // The app's own mark, not a system glyph: the menu bar is where people
            // recognise Lithe, and a stock `display` symbol is the same picture a
            // dozen other utilities use. The badges stay as symbols — they are
            // status, not identity, and only appear while that state is live.
            HStack(spacing: 2) {
                Image("MenuBarIcon")
                if center.isClamshell {
                    Image(systemName: "macbook.and.iphone")
                }
                if audio.isInputMuted {
                    Image(systemName: "mic.slash.fill")
                }
                if dpi.isActive {
                    Image(systemName: "lock.shield.fill")
                }
                if lid.isEngaged {
                    Image(systemName: "laptopcomputer")
                }
                // A new version waiting: the one reminder that shows without
                // opening anything, until the update window has been seen.
                if UpdateService.shared.pendingVersion != nil {
                    Image(systemName: "arrow.down.circle.fill")
                }
            }
            .accessibilityLabel("Lithe")
        }
        .menuBarExtraStyle(.window)
    }
}
