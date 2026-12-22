import NetworkKit
import SwiftUI
import UpkeepKit
import LitheUI

/// The menu bar panel: a remote for the Mac, as a floating lens of glass.
///
/// Reading down: which display, the capsule sliders reached for most, the
/// bubbles flicked on the way past, then one subject at a time chosen with a
/// sliding lens — the subject opens in its card in place rather than pushing
/// the rest off the screen. What it shows and in which order is the user's:
/// the pencil turns the panel into its own editor, and the window's Menu Bar
/// page edits the same layout. Anything set once and left alone is in the
/// window.
struct RootView: View {

    @Environment(DisplayCenter.self) private var center
    @Environment(ScrollService.self) private var scroll

    @State private var selectedUUID: String?
    @State private var feedback: String?
    @State private var showingSaveSheet = false
    @State private var editing = false
    @State private var reorder = PanelReorder()
    @FocusState private var focusedBubble: PanelItem?
    /// The subject open under the segment, if any. Starts closed every time
    /// the panel opens: the panel is short until a subject is asked for.
    @State private var subject: PanelItem?
    /// The sound details under the volume slider: outputs and the per-app
    /// mixer. Closed each time the panel opens, like a subject: the mixer's
    /// meters tap every app that is playing.
    @State private var showsMixer = false
    /// The other displays and the inputs, under the brightness slider.
    @State private var showsDisplays = false

    private let layoutStore = PanelLayoutStore.shared
    private let launch = Launch.shared
    private let audio = AudioService.shared
    private let caffeine = CaffeineService.shared
    private let presentation = PresentationMode.shared
    private let dockLock = DockLockService.shared
    private let brightness = BrightnessService.shared
    private let health = HealthService.shared
    private let micLock = MicLockService.shared
    private let headsets = HeadsetService.shared
    private let detached = DetachedDisplays.shared
    private let updates = UpdateService.shared
    /// Observed, not just held: the DPI engine starting or stopping has to
    /// redraw its switch.
    @StateObject private var dpi = BypassStatus()

    private var layout: PanelLayout { layoutStore.layout }

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.m) {
            if let pending = center.pendingRevert {
                revertBanner(pending)
            }
            if !editing, let version = updates.pendingVersion {
                updateBanner(version)
            }
            if !editing, updates.pendingVersion == nil, let version = launch.unseenNews {
                newsBanner(version)
            }
            if editing {
                editor
            } else {
                home
            }
        }
        .padding(LitheDesign.m)
        .frame(width: LitheDesign.panelWidth)
        .controlSize(.small)
        .lithePanelSurface()
        // Rebuilds the panel when the language changes; SwiftUI cannot see into
        // the strings bundle on its own.
        .id(center.settings.language.rawValue)
        .animation(LitheDesign.motion, value: feedback)
        .animation(LitheDesign.spring, value: editing)
        .onAppear {
            CommandPalette.shared.center = center
            HUDService.shared.isPanelOpen = true
            // The backlight may have been moved with the keyboard since the
            // panel was last open.
            center.syncBrightness()
            health.refresh()
        }
        .onDisappear {
            HUDService.shared.isPanelOpen = false
            editing = false
            subject = nil
            showsMixer = false
            showsDisplays = false
        }
        .sheet(isPresented: $showingSaveSheet) {
            SaveProfileView()
                .environment(center)
        }
    }

    private var screen: ScreenInfo? {
        center.screens.first { $0.uuid == selectedUUID } ?? center.screens.first
    }

    // MARK: Home

    private var home: some View {
        VStack(alignment: .leading, spacing: LitheDesign.m) {
            PanelStatusLine()
            if center.screens.count > 1, layout.isVisible(.brightness) || layout.isVisible(.display) {
                screenPicker
            }
            ForEach(layout.visible(.slider)) { item in
                slider(item)
            }
            if !layout.visible(.toggle).isEmpty {
                bubbles(layout.visible(.toggle))
            }
            subjects

            if let feedback {
                Label(feedback, systemImage: "checkmark.circle.fill")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, LitheDesign.m)
                    .frame(minHeight: LitheDesign.chipHeight)
                    .litheGlass(Capsule(), role: .control)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            footer
            Divider()
            editEntry
        }
    }

    /// Which display the brightness slider and the display card are about.
    private var screenPicker: some View {
        LitheCapsulePicker(
            selection: Binding(get: { screen?.uuid ?? "" }, set: { selectedUUID = $0 }),
            options: center.screens.map {
                .init($0.uuid, title: $0.isBuiltIn ? L10n.t("display.builtIn.short") : $0.name)
            }
        )
    }

    // MARK: Sliders

    @ViewBuilder
    private func slider(_ item: PanelItem) -> some View {
        switch item {
        case .brightness:
            if let screen { brightnessSlider(screen) }
        case .volume:
            volume
        case .scenes:
            PanelProfiles(say: say)
        default:
            EmptyView()
        }
    }

    private func brightnessSlider(_ screen: ScreenInfo) -> some View {
        let opens = BrightnessPanelDetails.hasContent(center.screens)
        return VStack(alignment: .leading, spacing: LitheDesign.xs) {
            BrightnessSlider(screen: screen, style: .capsule, disclosure: opens ? displaysDisclosure : nil)
            BrightnessNote(screen: screen)
                .padding(.horizontal, LitheDesign.s)
            if opens, showsDisplays {
                BrightnessPanelDetails(selected: screen)
                    .padding(.top, LitheDesign.xs)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(LitheDesign.spring, value: showsDisplays)
    }

    private var displaysDisclosure: LitheSlider.Disclosure {
        .init(
            isOpen: showsDisplays,
            label: L10n.t(showsDisplays ? "panel.displays.hide" : "panel.displays.show")
        ) {
            showsDisplays.toggle()
        }
    }

    private var volume: some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            LitheSlider(
                value: Binding(get: { audio.volume * 100 }, set: { audio.volume = $0 / 100 }),
                in: 0...100,
                symbol: audio.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: L10n.t("tab.audio"),
                valueText: "\(Int((audio.volume * 100).rounded()))",
                isEnabled: audio.canSetVolume,
                style: .capsule,
                disclosure: mixerDisclosure
            )

            if showsMixer {
                SoundPanelDetails { device in
                    say(L10n.t("home.feedback.output", device.name))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HeadsetsPanelSection()
        }
        .animation(LitheDesign.spring, value: showsMixer)
    }

    /// A click on the volume slider opens the sound details under it — which
    /// speakers, and each app's level — the way Control Center's sound slider
    /// opens; a drag still sets the volume.
    private var mixerDisclosure: LitheSlider.Disclosure {
        .init(
            isOpen: showsMixer,
            label: L10n.t(showsMixer ? "mixer.panel.hide" : "mixer.panel.show")
        ) {
            showsMixer.toggle()
        }
    }

    // MARK: Bubbles

    /// Four to a row; a fifth starts the next row.
    private func bubbles(_ items: [PanelItem]) -> some View {
        LazyVGrid(columns: Self.columns, spacing: LitheDesign.m) {
            ForEach(items) { item in
                toggle(item)
            }
        }
        .padding(.vertical, LitheDesign.xs)
    }

    /// One flat grid rather than rows of four: an item keeps its identity
    /// when it moves to another row, which a drag in the editor relies on.
    static let columns = Array(repeating: GridItem(.flexible(), spacing: LitheDesign.s), count: perRow)

    static let perRow = 4

    @ViewBuilder
    private func toggle(_ item: PanelItem) -> some View {
        switch item {
        case .micMute:
            LitheQuickToggle(
                L10n.t("quick.mic"),
                symbol: audio.isInputMuted ? "mic.slash.fill" : "mic.fill",
                isOn: audio.isInputMuted,
                tone: .bad,
                help: "\(L10n.t(audio.isInputMuted ? "home.state.muted" : "home.state.ready")) · \(HotkeyService.shared.label(for: .muteInput))"
            ) {
                audio.setInputMuted(!audio.isInputMuted)
                say(L10n.t(audio.isInputMuted ? "home.feedback.micOff" : "home.feedback.micOn"))
            }
            .overlay(alignment: .top) { MicLockBadge() }

        case .keepAwake:
            LitheQuickToggle(
                L10n.t("quick.awake"),
                symbol: caffeine.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                isOn: caffeine.isActive,
                // Orange while sleep is off with the lid shut: a Mac that can
                // overheat in a bag is worth a second look.
                tone: LidAwake.shared.isEngaged ? .warn : .accent,
                help: LidAwake.shared.isEngaged ? L10n.t("lid.badge") : L10n.t("caffeine")
            ) {
                caffeine.toggle()
                say(L10n.t(caffeine.isActive ? "home.feedback.awakeOn" : "home.feedback.awakeOff"))
            } menu: {
                ForEach(CaffeineService.Span.allCases) { span in
                    Button(span.minutes.map { L10n.t("caffeine.minutes", $0) } ?? L10n.t("caffeine.indefinite")) {
                        // The span is fixed when the assertion is taken, so a
                        // running one has to be dropped and taken again.
                        if caffeine.isActive { caffeine.stop() }
                        caffeine.span = span
                        caffeine.toggle()
                        say(L10n.t("home.feedback.awakeOn"))
                    }
                }
                Divider()
                Toggle(L10n.t("lid.enable"), isOn: Binding(
                    get: { caffeine.keepsAwakeWithLidClosed },
                    set: { caffeine.keepsAwakeWithLidClosed = $0 }
                ))
            }

        case .presentation:
            LitheQuickToggle(
                L10n.t("quick.presentation"),
                symbol: "rectangle.on.rectangle",
                isOn: presentation.isOn,
                help: L10n.t("presentation")
            ) {
                presentation.toggle()
                say(L10n.t(presentation.isOn ? "home.feedback.presentationOn" : "home.feedback.presentationOff"))
            }

        case .smoothScroll:
            LitheQuickToggle(
                L10n.t("quick.scroll"),
                symbol: "computermouse",
                isOn: scroll.isEnabled,
                help: L10n.t("scroll")
            ) {
                scroll.isEnabled.toggle()
                say(L10n.t(scroll.isEnabled ? "home.feedback.scrollOn" : "home.feedback.scrollOff"))
            }

        case .dockLock:
            LitheQuickToggle(
                L10n.t("quick.dock"),
                symbol: "dock.rectangle",
                isOn: dockLock.isEnabled,
                tone: dockLock.isEnabled && !dockLock.isTrusted ? .warn : .accent,
                help: dockLock.isEnabled && !dockLock.isTrusted
                    ? L10n.t("home.state.needsPermission")
                    : L10n.t("dock.mode.\(dockLock.mode.rawValue)")
            ) {
                setDockMode(dockLock.isEnabled ? .off : lastDockMode)
            } menu: {
                ForEach(DockLockService.Mode.allCases, id: \.self) { mode in
                    Button { setDockMode(mode) } label: {
                        if mode == dockLock.mode {
                            Label(L10n.t("dock.mode.\(mode.rawValue)"), systemImage: "checkmark")
                        } else {
                            Text(L10n.t("dock.mode.\(mode.rawValue)"))
                        }
                    }
                }
            }

        case .dpi:
            // Lit means the engine is listening now, or will be the moment it
            // is asked to. "Automatic" with no rule in effect used to light the
            // button while nothing listened; a tap on an unlit button now turns
            // DPI on for real, and the menu still offers Automatic.
            let dpiOn = dpi.isActive || Bypass.mode == .on
            LitheQuickToggle(
                L10n.t("quick.dpi"),
                symbol: dpi.isActive ? "lock.shield.fill" : "lock.shield",
                isOn: dpiOn,
                help: L10n.t("dpi.mode.\(Bypass.mode.rawValue)")
            ) {
                setDPIMode(dpiOn ? .off : .on)
            } menu: {
                ForEach(Bypass.Mode.allCases, id: \.self) { mode in
                    Button { setDPIMode(mode) } label: {
                        if mode == Bypass.mode {
                            Label(L10n.t("dpi.mode.\(mode.rawValue)"), systemImage: "checkmark")
                        } else {
                            Text(L10n.t("dpi.mode.\(mode.rawValue)"))
                        }
                    }
                }
            }

        case .keepMic:
            LitheQuickToggle(
                L10n.t("quick.keepMic"),
                symbol: "mic.badge.plus",
                isOn: micLock.isEnabled,
                help: L10n.t("micLock.toggle")
            ) {
                micLock.setEnabled(!micLock.isEnabled)
            }

        case .headphones:
            let connected = headsets.visibleHeadsets.contains(where: \.isConnected)
            LitheQuickToggle(
                L10n.t("quick.headphones"),
                symbol: connected ? "headphones" : "headphones",
                isOn: connected,
                help: L10n.t("hotkey.toggleHeadset")
            ) {
                if let message = headsets.toggleLast() { say(message) }
            } menu: {
                ForEach(headsets.visibleHeadsets) { headset in
                    Button {
                        headsets.toggle(headset)
                    } label: {
                        if headset.isConnected {
                            Label(headset.name, systemImage: "checkmark")
                        } else {
                            Text(headset.name)
                        }
                    }
                }
            }

        case .builtInDisplayOff:
            let usable = detached.isBuiltInOff || detached.canTurnOffBuiltIn(center.screens)
            LitheQuickToggle(
                L10n.t("quick.displayOff"),
                symbol: "laptopcomputer.slash",
                isOn: detached.isBuiltInOff,
                help: detached.whyNotBuiltIn(center.screens).map { L10n.t($0) } ?? L10n.t("builtin.off")
            ) {
                detached.setBuiltInOff(!detached.isBuiltInOff, screens: center.screens)
            }
            .disabled(!usable || detached.isBusy)
            .opacity(usable ? 1 : 0.45)

        case .xdrBoost:
            let boosting = (screen.flatMap { brightness.level(for: $0) } ?? 0) > 100
            let usable = screen.map { brightness.supportsBoost($0) } ?? false
            LitheQuickToggle(
                L10n.t("quick.xdr"),
                symbol: "sun.max.circle.fill",
                isOn: boosting,
                tone: .warn,
                help: usable ? L10n.t("xdr.allow") : L10n.t("xdr.unavailable")
            ) {
                guard let screen else { return }
                if boosting {
                    brightness.setLevel(100, for: screen)
                } else {
                    if !brightness.allowsAboveHundred { brightness.setAllowsAboveHundred(true) }
                    brightness.setLevel(BrightnessService.highest, for: screen)
                }
            }
            .disabled(!usable)
            .opacity(usable ? 1 : 0.45)

        default:
            EmptyView()
        }
    }

    /// The mode a click on the Dock switch turns back on: whichever one was in
    /// use last, so the click undoes the click before it.
    private var lastDockMode: DockLockService.Mode {
        UserDefaults.standard.string(forKey: "dockLastMode")
            .flatMap(DockLockService.Mode.init(rawValue:)) ?? .main
    }

    private func setDockMode(_ mode: DockLockService.Mode) {
        if mode != .off { UserDefaults.standard.set(mode.rawValue, forKey: "dockLastMode") }
        dockLock.mode = mode
        if dockLock.isEnabled && !dockLock.isTrusted { AccessibilityAccess.shared.request() }
        say(L10n.t("home.feedback.dockMode", L10n.t("dock.mode.\(mode.rawValue)")))
    }

    private func setDPIMode(_ mode: Bypass.Mode) {
        Bypass.mode = mode
        say(L10n.t("home.feedback.dpiMode", L10n.t("dpi.mode.\(mode.rawValue)")))
    }

    // MARK: Subjects

    /// The segment picks a subject and a second click on it closes it again;
    /// the card opens under it in place. The monitor card samples only while
    /// it is open, since it starts and stops the meter itself.
    @ViewBuilder
    private var subjects: some View {
        let shown = layout.visible(.subject)
        if !shown.isEmpty {
            let open = subject.flatMap { shown.contains($0) ? $0 : nil }
            VStack(alignment: .leading, spacing: LitheDesign.s) {
                LitheCapsulePicker(
                    optional: Binding(get: { open }, set: { subject = $0 }),
                    options: shown.map { .init($0, title: $0.label) }
                )
                if let open {
                    subjectCard(open)
                        .padding(LitheDesign.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .litheGroup()
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .clipped()
            .animation(LitheDesign.spring, value: open)
        }
    }

    @ViewBuilder
    private func subjectCard(_ item: PanelItem) -> some View {
        switch item {
        case .display: displayCard
        case .profiles: profilesCard
        case .monitor: monitorCard
        default: EmptyView()
        }
    }

    private var displayCard: some View {
        VStack(alignment: .leading, spacing: LitheDesign.xs) {
            Text(modeSummary)
                .font(LitheDesign.titleFont.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let screen {
                // Laid out directly rather than in a ScrollView: inside a
                // MenuBarExtra window a ScrollView resolves to zero ideal
                // height and silently swallows its content.
                DisplayRows(screen: screen, includesBrightness: false)
            } else {
                Text(L10n.t("empty.displays"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
            }
            BuiltInDisplayPanelRow()

            if let message = center.statusMessage {
                Text(message)
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(L10n.t("header.rescan"), systemImage: "arrow.clockwise") {
                    center.refreshNow()
                    center.syncBrightness()
                }
                Spacer()
                Button(L10n.t("panel.allSettings")) { LitheWindow.show(.displays) }
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderless)
            .font(LitheDesign.smallFont)
            .padding(.top, LitheDesign.xs)
        }
    }

    /// Scenes saved for the arrangement that is plugged in, one click each.
    private var profilesCard: some View {
        let matching = center.profiles.profiles(for: center.setKey)
        return VStack(alignment: .leading, spacing: LitheDesign.s) {
            Text(L10n.t("profiles"))
                .font(LitheDesign.titleFont)
            if matching.isEmpty {
                Text(L10n.t("profiles.none"))
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // A column, not a row: names have any length, and a row of three
            // long ones does not fit a panel.
            ForEach(matching) { profile in
                Button {
                    Task {
                        let ok = await center.apply(profile)
                        say(L10n.t(ok ? "home.feedback.sceneApplied" : "home.feedback.sceneFailed", profile.name))
                    }
                } label: {
                    Label(profile.name, systemImage: "play.fill")
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .litheChip()
                .disabled(center.isApplying)
            }
            Button {
                showingSaveSheet = true
            } label: {
                Label(L10n.t("profiles.saveCurrent"), systemImage: "plus")
            }
            .buttonStyle(.plain)
            .litheChip()
            .disabled(center.screens.isEmpty || center.isApplying)
        }
    }

    private var monitorCard: some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            MonitorCardView()
            HStack {
                Spacer()
                Button(L10n.t("upkeep.title")) { LitheWindow.show(.upkeep) }
                    .buttonStyle(.borderless)
                    .font(LitheDesign.smallFont.weight(.semibold))
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: LitheDesign.xs) {
            LitheRoundButton(
                systemName: "magnifyingglass",
                title: L10n.t("panel.search"),
                trailing: HotkeyService.shared.label(for: .commandPalette),
                help: L10n.t("palette.title")
            ) {
                CommandPalette.shared.show()
            }

            Spacer(minLength: LitheDesign.s)

            if center.isApplying {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(L10n.t("status.applying"))
            }

            if issueCount > 0 {
                Button {
                    LitheWindow.show(.health)
                } label: {
                    Label("\(issueCount)", systemImage: "exclamationmark.triangle.fill")
                        .font(LitheDesign.smallFont.weight(.semibold))
                        .foregroundStyle(LitheTone.warn.color)
                        .padding(.horizontal, LitheDesign.s)
                        .frame(minHeight: LitheDesign.roundButtonSize)
                        .litheGlass(Capsule(), role: .control, interactive: true)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(L10n.t("panel.warnings", issueCount))
            }

            LitheRoundButton(systemName: "gearshape", help: L10n.t("panel.settings")) {
                LitheWindow.show()
            }
            .keyboardShortcut(",", modifiers: .command)
            LitheRoundButton(systemName: "power", help: L10n.t("footer.quit")) {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    /// The way into the editor, as Control Center has it: a quiet line of its
    /// own at the very bottom, saying what it does.
    private var editEntry: some View {
        HStack {
            Button {
                editing = true
            } label: {
                Label(L10n.t("panel.edit.open"), systemImage: "square.grid.2x2")
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("panel.edit"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, LitheDesign.xs)
    }

    /// Things the health page would show in orange or red.
    private var issueCount: Int {
        health.checks.filter { $0.level == .problem || $0.level == .warning }.count
    }

    // MARK: Editing

    /// The panel as its own editor, the way Control Center edits itself: a
    /// red minus takes an item out, Available holds what is out, the green
    /// plus puts it back at the end, and a switch dragged onto another takes
    /// its place. Arrow keys move the focused switch.
    private var editor: some View {
        VStack(alignment: .leading, spacing: LitheDesign.m) {
            HStack {
                Text(L10n.t("panel.edit"))
                    .font(LitheDesign.titleFont)
                Spacer()
                Button(L10n.t("panel.edit.done")) { editing = false }
                    .litheButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }

            ForEach(layout.visible(.slider)) { item in
                HStack(spacing: LitheDesign.s) {
                    PanelEditMark(kind: .remove, item: item) { hide(item) }
                    editRow(item)
                }
            }

            let toggles = layout.visible(.toggle)
            if !toggles.isEmpty {
                LazyVGrid(columns: Self.columns, spacing: LitheDesign.m) {
                    ForEach(toggles) { item in
                        editBubble(item)
                    }
                }
                .padding(.vertical, LitheDesign.xs)
            }

            let subjects = layout.visible(.subject)
            if !subjects.isEmpty {
                VStack(spacing: 0) {
                    ForEach(subjects) { item in
                        HStack(spacing: LitheDesign.s) {
                            PanelEditMark(kind: .remove, item: item) { hide(item) }
                            subjectFace(item)
                        }
                        .padding(.horizontal, LitheDesign.m)
                        .frame(minHeight: LitheDesign.rowHeight - LitheDesign.xs)
                        .contentShape(Rectangle())
                        .panelReorderable(item, reorder: reorder, store: layoutStore)
                        if item != subjects.last { LitheDivider() }
                    }
                }
                .litheGroup()
            }

            if layout.visible(.slider).isEmpty && toggles.isEmpty && subjects.isEmpty {
                Text(L10n.t("panel.edit.empty"))
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
            }

            available

            HStack {
                Button(L10n.t("panel.edit.reset")) {
                    withAnimation(LitheDesign.spring) { layoutStore.update { $0.reset() } }
                }
                .buttonStyle(.borderless)
                .font(LitheDesign.smallFont)
                .disabled(layout.isStandard)
                Spacer()
            }
        }
        .panelReorderSpace(reorder) { item in
            dragCopy(item)
        }
    }

    /// What follows the pointer while an item is carried.
    @ViewBuilder
    private func dragCopy(_ item: PanelItem) -> some View {
        switch item.kind {
        case .toggle:
            bubbleFace(item)
        case .slider:
            sliderFace(item)
        case .subject:
            subjectFace(item)
                .padding(.horizontal, LitheDesign.m)
                .background(LitheDesign.wash, in: Capsule())
                .litheGlass(Capsule(), role: .control)
        }
    }

    private func subjectFace(_ item: PanelItem) -> some View {
        HStack(spacing: LitheDesign.s) {
            Text(item.label)
                .font(LitheDesign.headingFont)
            Spacer(minLength: LitheDesign.s)
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
        }
    }

    private func bubbleFace(_ item: PanelItem) -> some View {
        VStack(spacing: LitheDesign.xs) {
            LitheBubbleFace(symbol: item.symbol, isOn: false)
            Text(item.label)
                .font(LitheDesign.captionFont.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    /// A slider or subject as it shows in the editor: its mark and name on a
    /// capsule, not live.
    private func editRow(_ item: PanelItem) -> some View {
        sliderFace(item)
            .panelReorderable(item, reorder: reorder, store: layoutStore)
    }

    private func sliderFace(_ item: PanelItem) -> some View {
        HStack(spacing: LitheDesign.s) {
            Image(systemName: item.symbol)
                .font(LitheDesign.symbolFont)
                .frame(width: LitheDesign.xl)
            Text(item.label)
                .font(LitheDesign.bodyFont)
            Spacer(minLength: 0)
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, LitheDesign.m)
        .frame(height: LitheDesign.capsuleHeight)
        .background(LitheDesign.wash, in: Capsule())
        .contentShape(Capsule())
    }

    private func editBubble(_ item: PanelItem) -> some View {
        bubbleFace(item)
        .overlay(alignment: .topLeading) {
            PanelEditMark(kind: .remove, item: item) { hide(item) }
        }
        .contentShape(Rectangle())
        .panelReorderable(item, reorder: reorder, store: layoutStore)
        .focusable()
        // The system ring is drawn in the accent colour, which on this Mac is
        // red and read as an error box while dragging; a neutral ring
        // stands in for it.
        .focusEffectDisabled()
        .focused($focusedBubble, equals: item)
        .overlay {
            if focusedBubble == item, reorder.dragging == nil {
                Circle()
                    .strokeBorder(Color.primary.opacity(0.35), lineWidth: LitheDesign.hairline * 3)
                    .frame(width: LitheDesign.bubbleSize + LitheDesign.xs * 2, height: LitheDesign.bubbleSize + LitheDesign.xs * 2)
                    .offset(y: -LitheDesign.s)
                    .allowsHitTesting(false)
            }
        }
        .onMoveCommand { direction in
            withAnimation(LitheDesign.spring) {
                switch direction {
                case .left, .up: layoutStore.update { $0.moveEarlier(item) }
                case .right, .down: layoutStore.update { $0.moveLater(item) }
                @unknown default: break
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.name)
    }

    /// Hidden items, waiting to be put back.
    @ViewBuilder
    private var available: some View {
        let waiting = PanelItem.Kind.allCases.flatMap { layout.available($0) }
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            Text(L10n.t("panel.edit.available"))
                .font(LitheDesign.headingFont)
            Text(L10n.t("panel.edit.available.help"))
                .font(LitheDesign.captionFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !waiting.isEmpty {
                LazyVGrid(columns: Self.columns, spacing: LitheDesign.m) {
                    ForEach(waiting) { item in
                        bubbleFace(item)
                            .overlay(alignment: .topLeading) {
                                PanelEditMark(kind: .add, item: item) { show(item) }
                            }
                            .contentShape(Rectangle())
                            .panelReorderable(item, reorder: reorder, store: layoutStore)
                    }
                }
                .padding(.top, LitheDesign.xs)
            }
        }
        .padding(LitheDesign.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .litheGroup()
        .panelAvailableZone()
    }

    private func hide(_ item: PanelItem) {
        withAnimation(LitheDesign.spring) { layoutStore.update { $0.hide(item) } }
    }

    private func show(_ item: PanelItem) {
        withAnimation(LitheDesign.spring) { layoutStore.update { $0.show(item) } }
    }

    // MARK: Update banner

    /// A new version found on the schedule. One line and one button: the
    /// button brings up Sparkle's window with the release notes and the install.
    private func updateBanner(_ version: String) -> some View {
        HStack(spacing: LitheDesign.s) {
            Image(systemName: "arrow.down.circle.fill")
                .font(LitheDesign.symbolFont)
                .foregroundStyle(LitheTone.accent.color)
            Text(L10n.t("updates.ready", version))
                .font(LitheDesign.bodyFont)
                .lineLimit(1)
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("updates.install")) { updates.checkNow() }
                .litheButtonStyle(prominent: true)
        }
        .padding(.horizontal, LitheDesign.m)
        .padding(.vertical, LitheDesign.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .litheGroup()
    }

    // MARK: After an update

    /// Sparkle installs without a word, so a new ability would go unnoticed.
    /// One line, once; the cross is as good an answer as reading it.
    private func newsBanner(_ version: String) -> some View {
        HStack(spacing: LitheDesign.s) {
            Image(systemName: "sparkles")
                .font(LitheDesign.symbolFont)
                .foregroundStyle(LitheTone.accent.color)
                .accessibilityHidden(true)
            Text(L10n.t("news.updated", version))
                .font(LitheDesign.bodyFont)
                .lineLimit(1)
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("news.show")) { LitheWindow.showNews() }
                .litheButtonStyle()
            LitheIconButton(systemName: "xmark", help: L10n.t("news.dismiss")) { launch.newsSeen() }
        }
        .padding(.horizontal, LitheDesign.m)
        .padding(.vertical, LitheDesign.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .litheGroup()
    }

    // MARK: Revert banner

    /// Shown while an unproven mode is on screen. Wording leads with the question
    /// because the reader may be squinting at a barely-legible display.
    private func revertBanner(_ pending: DisplayCenter.PendingRevert) -> some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            Text(L10n.t("revert.title"))
                .font(LitheDesign.headingFont)
            Text(L10n.t(
                "revert.body",
                pending.screenName, pending.applied.summary, pending.secondsLeft
            ))
            .font(LitheDesign.captionFont)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L10n.t("revert.keep")) { center.confirmPendingMode() }
                    .litheButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
                Button(L10n.t("revert.undo")) { Task { await center.revertPendingMode() } }
                    .litheButtonStyle()
            }
        }
        .padding(LitheDesign.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LitheTone.warn.color.opacity(0.16),
            in: RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
        )
    }

    private func say(_ message: String) {
        feedback = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if feedback == message { feedback = nil }
        }
    }

    // MARK: Summaries

    private var modeSummary: String {
        guard let screen else { return L10n.t("header.noDisplays") }
        return center.currentMode(for: screen)?.summary ?? screen.name
    }
}
