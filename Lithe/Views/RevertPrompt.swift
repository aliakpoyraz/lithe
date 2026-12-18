import AppKit
import SwiftUI
import LitheUI

/// The "does the picture look right?" question after a risky display change,
/// in a window of its own on the display that changed.
///
/// It used to be asked only inside the panel and the window, and that was not
/// enough: turning on virtual HiDPI reshuffles the displays, the window's row
/// that carried the question can vanish with it, and fifteen seconds later
/// everything was undone without the question ever having been seen. This is
/// the system's own display dialog in Lithe's clothes: centred on the display,
/// above everything including the dimming overlay, on every Space, and it does
/// not pull Lithe to the front.
///
/// The countdown itself stays in `DisplayCenter`; this only shows it. Keep or
/// Undo here, in the panel or in the window all end the same countdown, and
/// whichever answers first closes the rest.
@MainActor
final class RevertPrompt {

    static let shared = RevertPrompt()

    private var panel: NSPanel?
    private var screenUUID: String?
    private var screenObserver: NSObjectProtocol?

    private init() {}

    func show(forScreen uuid: String) {
        let panel = panel ?? makePanel()
        self.panel = panel
        screenUUID = uuid
        place()
        panel.orderFrontRegardless()
        // Key, so Return and Escape answer it, without activating Lithe.
        panel.makeKey()

        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                // The new arrangement is still settling when the first notice
                // arrives; place again once it has.
                Task { @MainActor in
                    self?.place()
                    try? await Task.sleep(for: .milliseconds(400))
                    self?.place()
                }
            }
        }
    }

    func close() {
        panel?.orderOut(nil)
        screenUUID = nil
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
    }

    // MARK: Placement

    private func place() {
        // Only while there is a question: measured without one, the window
        // shrank to its padding.
        guard let panel, screenUUID != nil, DisplayCenter.shared.pendingRevert != nil else { return }
        if let host = panel.contentView?.subviews.first ?? panel.contentView {
            let size = host.fittingSize
            if size.width > 0, size.height > 0 { panel.setContentSize(size) }
        }
        guard let frame = (screenUUID.flatMap(Self.screen(forUUID:)) ?? NSScreen.main)?.frame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
        // The shadow is taken from what is drawn; taken before the glass had
        // its rounded shape, it came out as a square.
        panel.invalidateShadow()
    }

    /// The screen the display is shown on. A display mirrored onto another —
    /// which is what virtual HiDPI does to it — has no screen of its own, so
    /// the one it mirrors stands in.
    private static func screen(forUUID uuid: String) -> NSScreen? {
        guard var displayID = ScreenInfo.displayID(forUUID: uuid) else { return nil }
        if CGDisplayIsInMirrorSet(displayID) != 0 {
            let master = CGDisplayMirrorsDisplay(displayID)
            if master != kCGNullDirectDisplay { displayID = master }
        }
        return NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        }
    }

    // MARK: Window

    private func makePanel() -> NSPanel {
        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: LitheDesign.promptWidth, height: LitheDesign.promptWidth),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        // Above the dimming overlay, which itself sits at screen-saver level: a
        // question asked behind a darkened picture is not asked at all.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .alertPanel

        let host = NSHostingView(rootView: RevertPromptView())
        host.frame.size = host.fittingSize
        panel.contentView = LitheGlass.backdrop(holding: host, cornerRadius: LitheDesign.panelRadius)
        panel.setContentSize(host.fittingSize)
        return panel
    }

    /// A borderless panel refuses key status by default, and then Return and
    /// Escape would reach whatever app is in front instead.
    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }
}

/// What the prompt shows: the question, the display and mode, the seconds
/// left as a ring, and the two answers.
private struct RevertPromptView: View {

    private let center = DisplayCenter.shared

    var body: some View {
        VStack(spacing: LitheDesign.m) {
            if let pending = center.pendingRevert {
                ring(pending.secondsLeft)
                    .padding(.top, LitheDesign.xs)

                Text(L10n.t("revert.title"))
                    .font(LitheDesign.titleFont)
                    .multilineTextAlignment(.center)

                Text(L10n.t("revert.body", pending.screenName, pending.applied.summary, pending.secondsLeft))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: LitheDesign.s) {
                    Button {
                        Task { await center.revertPendingMode() }
                    } label: {
                        Text(L10n.t("revert.undo")).frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut(.cancelAction)
                    .litheButtonStyle()

                    Button {
                        center.confirmPendingMode()
                    } label: {
                        Text(L10n.t("revert.keep")).frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut(.defaultAction)
                    .litheButtonStyle(prominent: true)
                }
                .controlSize(.large)
                .padding(.top, LitheDesign.xs)
            }
        }
        .padding(LitheDesign.xl)
        .frame(width: LitheDesign.promptWidth)
        .id(center.settings.language.rawValue)
    }

    private func ring(_ seconds: Int) -> some View {
        ZStack {
            Circle()
                .stroke(LitheDesign.wash, lineWidth: LitheDesign.xs)
            Circle()
                .trim(from: 0, to: CGFloat(seconds) / CGFloat(DisplayCenter.revertSeconds))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: LitheDesign.xs, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: seconds)
            Text("\(seconds)")
                .font(LitheDesign.bigFont.monospacedDigit())
                .contentTransition(.numericText(countsDown: true))
        }
        .frame(width: LitheDesign.ringSize, height: LitheDesign.ringSize)
        .accessibilityHidden(true)
    }
}
