import NetworkKit
import SwiftUI
import LitheUI

/// Names a new scene and decides how much of the machine's state rides along.
struct SaveProfileView: View {

    @Environment(DisplayCenter.self) private var center
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var includeBrightness = false
    @State private var includeInput = false
    @State private var includeAudio = false
    @State private var includeDPI = false
    @State private var includeCaffeine = false
    @State private var autoApply = true
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.m) {
            HStack(spacing: LitheDesign.m) {
                LitheBubbleFace(symbol: "rectangle.stack.badge.plus", isOn: true)
                Text(L10n.t("save.title"))
                    .font(LitheDesign.titleFont)
            }

            TextField(L10n.t("save.name"), text: $name)
                .textFieldStyle(.plain)
                .font(LitheDesign.bodyFont)
                .padding(.horizontal, LitheDesign.m)
                .frame(height: LitheDesign.fieldHeight)
                .background(LitheDesign.wash, in: Capsule())
                .onSubmit(save)

            VStack(alignment: .leading, spacing: LitheDesign.s) {
                ForEach(center.screens) { screen in
                    HStack(spacing: LitheDesign.s) {
                        Image(systemName: screen.isBuiltIn ? "laptopcomputer" : "display")
                            .foregroundStyle(.secondary)
                        Text(screen.name)
                            .font(LitheDesign.bodyFont)
                        Spacer()
                        Text(center.currentMode(for: screen)?.summary ?? "?")
                            .font(LitheDesign.captionFont.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(LitheDesign.m)
            .litheGroup()

            LitheRows {
                LitheToggleRow(L10n.t("save.autoApply"), isOn: $autoApply)
                LitheToggleRow(
                    L10n.t("save.includeBrightness"),
                    help: L10n.t("save.includeBrightness.help"),
                    isOn: $includeBrightness
                )
                // Left off by default, every one of them: a scene that quietly
                // moves the sound or flips the DPI switch is a scene nobody
                // trusts twice.
                if center.screens.contains(where: { MonitorService.shared.canSwitchInput($0) }) {
                    LitheToggleRow(
                        L10n.t("save.includeInput"),
                        hint: L10n.t("save.includeInput.help"),
                        isOn: $includeInput
                    )
                }
                if let output = AudioService.shared.currentOutput {
                    LitheToggleRow(L10n.t("save.includeAudio", output.name), isOn: $includeAudio)
                }
                LitheToggleRow(L10n.t("save.includeDPI", dpiModeLabel), isOn: $includeDPI)
                LitheToggleRow(L10n.t("save.includeCaffeine"), isOn: $includeCaffeine)
            }

            HStack(spacing: LitheDesign.s) {
                Spacer()
                Button(L10n.t("save.cancel")) { dismiss() }
                    .litheButtonStyle()
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t("save.confirm"), action: save)
                    .litheButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty || saving)
            }
            .controlSize(.large)
        }
        .controlSize(.small)
        .padding(LitheDesign.xl)
        .frame(width: LitheDesign.promptWidth + LitheDesign.xl)
        .litheEscape { dismiss() }
        .onAppear { if name.isEmpty { name = center.suggestedProfileName() } }
        .overlay {
            if saving {
                ProgressView()
                    .padding(LitheDesign.xl)
                    .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous))
            }
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var dpiModeLabel: String {
        switch Bypass.mode {
        case .auto: return L10n.t("dpi.mode.auto")
        case .on: return L10n.t("dpi.mode.on")
        case .off: return L10n.t("dpi.mode.off")
        }
    }

    private func save() {
        guard !trimmedName.isEmpty, !saving else { return }
        saving = true
        Task {
            var profile = await center.captureProfile(
                named: trimmedName,
                includeBrightness: includeBrightness,
                includeInput: includeInput,
                includeAudio: includeAudio,
                includeDPI: includeDPI,
                includeCaffeine: includeCaffeine
            )
            if !autoApply {
                profile.autoApply = false
                center.profiles.update(profile)
            }
            saving = false
            dismiss()
        }
    }
}
