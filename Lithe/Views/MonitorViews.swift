import SwiftUI
import LitheUI

// What a monitor can do beyond showing a picture. Every row here is absent,
// not disabled, on a display that cannot do it.

// MARK: - Input

/// Which of its inputs the monitor shows, and the list it is picked from.
struct InputRows: View {

    let screen: ScreenInfo

    @State private var editing = false
    private let monitors = MonitorService.shared

    var body: some View {
        if monitors.canSwitchInput(screen) {
            LitheSettingRow(L10n.t("input"), detail: unknown) {
                InputPicker(screen: screen)
                LitheIconButton(systemName: "slider.horizontal.3", help: L10n.t("input.edit")) {
                    editing.toggle()
                }
            }
            .animation(LitheDesign.spring, value: editing)
            if editing {
                InputEditor(screen: screen)
            }
        }
    }

    /// The monitor is on something the list has no name for.
    private var unknown: String? {
        guard monitors.currentInput(of: screen) == nil, let code = monitors.states[screen.uuid]?.input else { return nil }
        return L10n.t("input.unknown", MonitorInput.text(for: code))
    }
}

/// The inputs side by side while they fit, a menu once they do not.
struct InputPicker: View {

    let screen: ScreenInfo
    var fills = false
    private let monitors = MonitorService.shared

    var body: some View {
        let inputs = monitors.offeredInputs(for: screen)
        let selection = Binding<UUID?>(
            get: { monitors.currentInput(of: screen)?.id },
            set: { id in
                if let input = inputs.first(where: { $0.id == id }) { monitors.switchInput(of: screen, to: input) }
            }
        )
        ViewThatFits(in: .horizontal) {
            if inputs.count <= 4 {
                LitheCapsulePicker(
                    optional: selection,
                    options: inputs.map { .init($0.id, title: $0.name) },
                    fills: fills
                )
            }
            Picker(L10n.t("input"), selection: selection) {
                if selection.wrappedValue == nil { Text(verbatim: "?").tag(UUID?.none) }
                ForEach(inputs) { Text($0.name).tag(Optional($0.id)) }
            }
            .litheMenuPicker()
        }
    }
}

/// Names, codes and which ones are offered. The codes are only standard on
/// paper, so the monitor's own answer is there to copy from.
private struct InputEditor: View {

    let screen: ScreenInfo
    private let monitors = MonitorService.shared

    var body: some View {
        let inputs = monitors.inputs(for: screen.uuid)
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            ForEach(inputs) { input in
                HStack(spacing: LitheDesign.s) {
                    TextField(L10n.t("input.name"), text: name(input))
                        .textFieldStyle(.roundedBorder)
                    CodeField(code: input.code) { code in change(input) { $0.code = code } }
                    LitheIconButton(systemName: "minus.circle", help: L10n.t("input.remove", input.name)) {
                        monitors.setInputs(inputs.filter { $0.id != input.id }, for: screen.uuid)
                    }
                    .disabled(inputs.count < 2)
                    LitheSwitch(
                        Binding(get: { input.isShown }, set: { on in change(input) { $0.isShown = on } }),
                        label: L10n.t("input.show", input.name)
                    )
                    .controlSize(.small)
                    .help(L10n.t("input.show", input.name))
                }
            }
            HStack(spacing: LitheDesign.m) {
                Button(L10n.t("input.add"), systemImage: "plus") { add(to: inputs) }
                    .disabled(inputs.count >= 8)
                Spacer(minLength: 0)
                Button(L10n.t("input.reset")) { monitors.setInputs(nil, for: screen.uuid) }
                    .disabled(monitors.editedInputs[screen.uuid] == nil)
            }
            .buttonStyle(.borderless)
            .font(LitheDesign.smallFont)
            if let code = monitors.states[screen.uuid]?.input {
                Text(L10n.t("input.help", MonitorInput.text(for: code))).litheFootnote()
            }
        }
        .font(LitheDesign.smallFont)
        .padding(.bottom, LitheDesign.s)
    }

    private func name(_ input: MonitorInput) -> Binding<String> {
        Binding(get: { input.name }, set: { text in change(input) { $0.name = String(text.prefix(24)) } })
    }

    private func change(_ input: MonitorInput, _ edit: (inout MonitorInput) -> Void) {
        var list = monitors.inputs(for: screen.uuid)
        guard let index = list.firstIndex(where: { $0.id == input.id }) else { return }
        edit(&list[index])
        monitors.setInputs(list, for: screen.uuid)
    }

    /// Starts from what the monitor is on now, when that has no name yet.
    private func add(to inputs: [MonitorInput]) {
        let current = (monitors.states[screen.uuid]?.input).flatMap { inputs.matching(code: $0) == nil ? $0 & 0xFF : nil }
        let free = MonitorInput.codes.first { code in inputs.matching(code: code) == nil } ?? 1
        monitors.setInputs(inputs + [MonitorInput(name: L10n.t("input.new"), code: current ?? free)], for: screen.uuid)
    }
}

/// A code as the manuals write it, `0x0F`, that also takes a plain `15`. What
/// is typed counts once it is a code; until then nothing changes.
private struct CodeField: View {

    let code: Int
    let set: (Int) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(L10n.t("input.code"), text: $text)
            .textFieldStyle(.roundedBorder)
            .font(LitheDesign.smallFont.monospacedDigit())
            .frame(width: LitheDesign.sliderTrailing)
            .focused($isFocused)
            .help(L10n.t("input.code"))
            .onAppear { text = MonitorInput.text(for: code) }
            .onChange(of: code) { if !isFocused { text = MonitorInput.text(for: code) } }
            .onChange(of: isFocused) { if !isFocused { commit() } }
            .onSubmit(commit)
    }

    private func commit() {
        if let value = MonitorInput.code(from: text), value != code { set(value) }
        text = MonitorInput.text(for: MonitorInput.code(from: text) ?? code)
    }
}

// MARK: - Which way round

struct RotationRow: View {

    @Environment(DisplayCenter.self) private var center
    let screen: ScreenInfo

    var body: some View {
        if center.rotatable.contains(screen.uuid) {
            LitheSettingRow(L10n.t("rotation")) {
                LitheCapsulePicker(
                    selection: Binding(
                        get: { screen.rotation },
                        set: { degrees in Task { await center.rotate(screen, to: degrees) } }
                    ),
                    options: DisplayRotator.angles.map { .init($0, title: "\($0)°") },
                    fills: false
                )
                .disabled(center.isApplying || center.pendingRevert != nil)
            }
        }
    }
}

// MARK: - Taking a monitor out

/// Leaves a monitor plugged in and out of use.
struct DetachRow: View {

    @Environment(DisplayCenter.self) private var center
    let screen: ScreenInfo
    private let detached = DetachedDisplays.shared

    var body: some View {
        if !screen.isBuiltIn, detached.canDetach(screen, among: center.screens) {
            LitheSettingRow(L10n.t("detach"), hint: L10n.t(detached.failed.contains(screen.uuid) ? "builtin.failed" : "detach.help")) {
                Button(L10n.t("detach.do")) { Task { await detached.turnOff(screen) } }
                    .litheButtonStyle()
                    .fixedSize()
                    .disabled(detached.isBusy || center.isApplying)
            }
        }
    }
}

/// The monitors held out of use. They are in no other list any more, so this
/// is the way back.
struct DetachedCard: View {

    private let detached = DetachedDisplays.shared

    var body: some View {
        if !detached.externals.isEmpty {
            LitheCard(L10n.t("detach.section"), symbol: "display.trianglebadge.exclamationmark", footer: L10n.t("detach.section.help")) {
                ForEach(detached.externals) { record in
                    LitheSettingRow(
                        record.name ?? L10n.t("detach.unnamed"),
                        hint: detached.failed.contains(record.uuid) ? L10n.t("detach.failed") : nil
                    ) {
                        Button(L10n.t("detach.undo")) { Task { await detached.turnOn([record]) } }
                            .litheButtonStyle(prominent: true)
                            .fixedSize()
                            .disabled(detached.isBusy)
                    }
                }
            }
        }
    }
}

// MARK: - Keys and places

/// The two standing jobs external monitors get: the Mac's own keys, and staying
/// where they were put.
struct ExternalDisplayCard: View {

    @Environment(DisplayCenter.self) private var center
    private let keys = MonitorKeyService.shared
    private let arrangement = ArrangementService.shared

    var body: some View {
        if keys.isEnabled || arrangement.isEnabled || center.screens.contains(where: { !$0.isBuiltIn }) {
            LitheCard(L10n.t("externals.section"), symbol: "display.2", footer: L10n.t("keys.help")) {
                LitheToggleRow(L10n.t("keys.enable"), isOn: Binding(
                    get: { keys.isEnabled },
                    set: { keys.isEnabled = $0 }
                ))
                if keys.isEnabled { AccessNotice() }
                LitheToggleRow(
                    L10n.t("arrangement.enable"),
                    hint: L10n.t("arrangement.help"),
                    isOn: Binding(get: { arrangement.isEnabled }, set: { arrangement.setEnabled($0) })
                )
            }
        }
    }
}

// MARK: - Panel

/// What opens under the panel's brightness slider: the other displays' levels
/// and the inputs of the monitors that can switch.
struct BrightnessPanelDetails: View {

    @Environment(DisplayCenter.self) private var center
    /// The display the capsule above is already about.
    let selected: ScreenInfo
    private let monitors = MonitorService.shared

    static func hasContent(_ screens: [ScreenInfo]) -> Bool {
        screens.count > 1 || screens.contains { MonitorService.shared.canSwitchInput($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.m) {
            ForEach(center.screens.filter { $0.uuid != selected.uuid || monitors.canSwitchInput($0) }) { screen in
                VStack(alignment: .leading, spacing: LitheDesign.xs) {
                    Text(screen.isBuiltIn ? L10n.t("display.builtIn.short") : screen.name)
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if screen.uuid != selected.uuid {
                        BrightnessSlider(screen: screen)
                    }
                    if monitors.canSwitchInput(screen) {
                        InputPicker(screen: screen, fills: true)
                    }
                }
            }
        }
        .padding(LitheDesign.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .litheGroup()
    }
}
