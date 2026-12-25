import AppKit
import SwiftUI
import LitheUI

/// The first thing someone new sees: what they came for, the one permission
/// that needs, and where Lithe went.
///
/// A menu bar app that starts without a word looks like an app that did not
/// start. Everything asked here can be changed later, and skipping leaves the
/// standard panel. Settings opens it again.
@MainActor
enum WelcomeWindow {

    private static var window: NSWindow?
    private static let lifecycle = Lifecycle()

    static var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    static func show() {
        NSApp.setActivationPolicy(.regular)
        let window = window ?? make()
        self.window = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        Launch.shared.welcomeShown()
    }

    static func close() {
        window?.close()
    }

    private static func make() -> NSWindow {
        let created = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: LitheDesign.welcomeWidth, height: LitheDesign.welcomeWidth),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.title = L10n.t("welcome.window")
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.isOpaque = false
        created.backgroundColor = .clear
        created.isReleasedWhenClosed = false
        created.isMovableByWindowBackground = true
        created.delegate = lifecycle
        created.contentViewController = LitheGlassHostingController(
            rootView: WelcomeView(close: { WelcomeWindow.close() }),
            cornerRadius: LitheDesign.windowRadius
        )
        return created
    }

    private final class Lifecycle: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            // A fresh one next time, starting at the first step.
            WelcomeWindow.window = nil
            if !LitheWindow.isOpen, !TrackpadTourWindow.isOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

struct WelcomeView: View {

    enum Step: Int, CaseIterable {
        case choose, permission, done
    }

    let close: () -> Void

    @State private var step: Step
    @State private var choices: Set<WelcomeChoice>
    /// What the panel shows now; only the differences are applied, so opening
    /// this again never reorders a panel someone has arranged.
    @State private var before: Set<WelcomeChoice>
    /// Nothing has been chosen yet: the standard panel shows everything, and
    /// none of it was asked for.
    @State private var isFirst: Bool
    /// What this window turned on, to turn off again if it is unticked. A
    /// feature somebody turned on elsewhere is not its business.
    @State private var turnedOn: Set<WelcomeChoice> = []

    private let access = AccessibilityAccess.shared
    private let store = PanelLayoutStore.shared

    init(
        step: Step = .choose,
        isFirst: Bool = Launch.shared.needsWelcome,
        close: @escaping () -> Void
    ) {
        self.close = close
        let current = PanelLayoutStore.shared.layout.choices
        _before = State(initialValue: current)
        _isFirst = State(initialValue: isFirst)
        _step = State(initialValue: step)
        // Someone new starts from an empty list and says what they want;
        // someone returning sees what they have.
        _choices = State(initialValue: isFirst ? [] : current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.l) {
            steps
            switch step {
            case .choose: choose
            case .permission: permission
            case .done: done
            }
        }
        .padding(LitheDesign.xl)
        .padding(.top, LitheDesign.l)
        .frame(width: LitheDesign.welcomeWidth)
        .animation(LitheDesign.motion, value: step)
    }

    // MARK: Steps

    private var steps: some View {
        HStack(spacing: LitheDesign.s) {
            ForEach(Step.allCases, id: \.self) { item in
                Text(L10n.t("welcome.step.\(item.rawValue + 1)"))
                    .font(item == step ? LitheDesign.headingFont : LitheDesign.bodyFont)
                    .foregroundStyle(item == step ? Color.primary : Color.secondary)
                    .padding(.horizontal, LitheDesign.m)
                    .frame(height: LitheDesign.chipHeight + LitheDesign.xs)
                    .background {
                        if item == step { Capsule().fill(LitheDesign.wash) }
                    }
                    .accessibilityAddTraits(item == step ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.t("welcome.progress", step.rawValue + 1, Step.allCases.count))
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: LitheDesign.xs) {
            Text(title)
                .font(LitheDesign.bigFont)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(LitheDesign.bodyFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 1. What for

    @ViewBuilder
    private var choose: some View {
        heading(L10n.t("welcome.choose.title"), L10n.t("welcome.choose.body"))

        LitheRows {
            ForEach(WelcomeChoice.allCases) { choice in
                HStack(spacing: LitheDesign.m) {
                    Image(systemName: choice.symbol)
                        .font(LitheDesign.navSymbolFont)
                        .foregroundStyle(.secondary)
                        .frame(width: LitheDesign.iconColumn)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(L10n.t("welcome.\(choice.rawValue)"))
                            .font(LitheDesign.bodyFont)
                        Text(choice.permissionNote)
                            .font(LitheDesign.captionFont)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: LitheDesign.s)
                    LitheSwitch(Binding(
                        get: { choices.contains(choice) },
                        set: { if $0 { choices.insert(choice) } else { choices.remove(choice) } }
                    ), label: L10n.t("welcome.\(choice.rawValue)"))
                }
                .frame(minHeight: LitheDesign.capsuleHeight + LitheDesign.s)
                .contentShape(Rectangle())
                .onTapGesture {
                    if choices.contains(choice) { choices.remove(choice) } else { choices.insert(choice) }
                }
                .accessibilityElement(children: .combine)
            }
        }

        HStack(spacing: LitheDesign.s) {
            Text(permissionCount)
                .font(LitheDesign.smallFont)
                .foregroundStyle(.secondary)
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("welcome.skip"), action: close)
                .litheButtonStyle()
                .keyboardShortcut(.cancelAction)
            Button(L10n.t("welcome.continue")) {
                apply()
                step = needsPermission ? .permission : .done
            }
            .litheButtonStyle(prominent: true)
            .keyboardShortcut(.defaultAction)
            .disabled(choices.isEmpty)
        }
        .controlSize(.large)
    }

    private var needsPermission: Bool {
        !access.isGranted && choices.contains { $0.permission == .accessibility }
    }

    private var permissionCount: String {
        needsPermission ? L10n.t("welcome.permissions.one", AccessPane.current.name) : L10n.t("welcome.permissions.none")
    }

    /// Takes effect at once, so closing the window at the next step loses
    /// nothing. Runs again after going back.
    private func apply() {
        store.update { $0.adapt(from: before, to: choices) }
        for choice in isFirst ? choices : choices.subtracting(before) where turn(choice, on: true) {
            turnedOn.insert(choice)
        }
        for choice in turnedOn.subtracting(choices) {
            _ = turn(choice, on: false)
            turnedOn.remove(choice)
        }
        before = choices
        isFirst = false
    }

    /// The choices that are a feature to switch on as well as a place in the
    /// panel. True when that changed something.
    private func turn(_ choice: WelcomeChoice, on: Bool) -> Bool {
        switch choice {
        case .mouse where ScrollService.shared.isEnabled != on:
            ScrollService.shared.isEnabled = on
        case .awake where CaffeineService.shared.keepsAwakeWithLidClosed != on:
            CaffeineService.shared.keepsAwakeWithLidClosed = on
        default:
            return false
        }
        return true
    }

    // MARK: 2. The permission

    @ViewBuilder
    private var permission: some View {
        heading(L10n.t("welcome.permission.title"), L10n.t("welcome.permission.body"))

        if access.isGranted {
            Label(L10n.t("welcome.permission.granted"), systemImage: "checkmark.circle.fill")
                .font(LitheDesign.headingFont)
                .foregroundStyle(LitheTone.ok.color)
                .padding(.vertical, LitheDesign.s)
        } else {
            AccessNotice()
                .padding(.horizontal, LitheDesign.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .litheGroup()
        }

        HStack(spacing: LitheDesign.s) {
            Button(L10n.t("welcome.back")) { step = .choose }
                .litheButtonStyle()
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t(access.isGranted ? "welcome.continue" : "welcome.later")) { step = .done }
                .litheButtonStyle(prominent: access.isGranted)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
    }

    // MARK: 3. Where it went

    @ViewBuilder
    private var done: some View {
        heading(L10n.t("welcome.done.title"), L10n.t("welcome.done.body"))

        VStack(spacing: LitheDesign.m) {
            Image("MenuBarIcon")
                .padding(.horizontal, LitheDesign.m)
                .frame(height: LitheDesign.chipHeight)
                .background(LitheDesign.wash, in: Capsule())
            Image(systemName: "arrow.down")
                .font(LitheDesign.symbolFont)
                .foregroundStyle(.tertiary)
            let toggles = Array(store.layout.visible(.toggle).prefix(RootView.perRow))
            if !toggles.isEmpty {
                HStack(spacing: LitheDesign.l) {
                    ForEach(toggles) { item in
                        VStack(spacing: LitheDesign.xs) {
                            LitheBubbleFace(symbol: item.symbol, isOn: false)
                            Text(item.label)
                                .font(LitheDesign.captionFont)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(LitheDesign.l)
        .frame(maxWidth: .infinity)
        .litheGroup()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("welcome.done.body"))

        HStack(spacing: LitheDesign.s) {
            Button(L10n.t("welcome.openWindow")) {
                close()
                LitheWindow.show()
            }
            .litheButtonStyle()
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("welcome.finish"), action: close)
                .litheButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
    }
}

extension WelcomeChoice {

    var symbol: String {
        switch self {
        case .displays: return "display"
        case .microphone: return "mic.slash"
        case .mouse: return "computermouse"
        case .awake: return "cup.and.saucer"
        case .network: return "globe"
        case .upkeep: return "internaldrive"
        }
    }

    /// Exactly what will be asked for, by name.
    @MainActor
    var permissionNote: String {
        switch permission {
        case .accessibility: return L10n.t("welcome.needs.access", AccessPane.current.name)
        case .password: return L10n.t("welcome.needs.password")
        case .none: return L10n.t(self == .upkeep ? "welcome.needs.noFullDisk" : "welcome.needs.none")
        }
    }
}
