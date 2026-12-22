import NetworkKit
import SwiftUI
import LitheUI

/// Lithe's own preferences, its shortcuts, and what it is.
struct SettingsView: View {

    @Environment(DisplayCenter.self) private var center
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        @Bindable var settings = center.settings
        @Bindable var hud = HUDService.shared

        LitheCardGrid {
            LitheCard(L10n.t("app.name"), symbol: "gearshape") {
                LitheSettingRow(L10n.t("language")) {
                    Picker("", selection: $settings.language) {
                        ForEach(L10n.Language.allCases) { language in
                            Text(language.nativeName).tag(language)
                        }
                    }
                    .litheMenuPicker()
                }
                LitheToggleRow(L10n.t("settings.launchAtLogin"), isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        launchAtLogin = newValue
                        // macOS refuses registration while the user has the item
                        // disabled in System Settings; only they can undo that.
                        if !LaunchAtLogin.set(newValue) {
                            launchAtLogin = LaunchAtLogin.isEnabled
                        }
                    }
                ))
                LitheToggleRow(L10n.t("hud.enable"), hint: L10n.t("hud.enable.help"), isOn: $hud.isEnabled)
                LitheSettingRow(L10n.t("welcome.window")) {
                    Button(L10n.t("welcome.open")) { WelcomeWindow.show() }
                        .litheButtonStyle()
                }
            }

            LitheCard(L10n.t("tab.display"), symbol: "display") {
                LitheToggleRow(L10n.t("settings.autoApply"), isOn: $settings.autoApplyProfiles)
                LitheToggleRow(L10n.t("settings.persist"), hint: L10n.t("settings.persist.help"), isOn: $settings.persistModeChanges)
                LitheToggleRow(L10n.t("settings.showLowRes"), isOn: $settings.showLowResolutionTwins)
                LitheToggleRow(L10n.t("settings.showHidden"), hint: L10n.t("settings.showHidden.help"), isOn: $settings.showHiddenModes)
            }

            UpdatesCard()

            TransferCard()

            LitheCard(L10n.t("hotkeys"), symbol: "command", footer: L10n.t("hotkey.help")) {
                HotkeysView()
            }
            .litheFullWidth()

        }
    }
}

/// New versions: the daily check, and a check on demand.
private struct UpdatesCard: View {

    private let updates = UpdateService.shared

    var body: some View {
        LitheCard(L10n.t("updates.title"), symbol: "arrow.down.circle", footer: L10n.t("updates.privacy")) {
            if updates.isEnabled {
                LitheToggleRow(L10n.t("updates.auto"), isOn: Binding(
                    get: { updates.automaticallyChecks },
                    set: { updates.automaticallyChecks = $0 }
                ))
                LitheSettingRow(L10n.t("updates.version", AppVersion.short), detail: lastCheck) {
                    Button(L10n.t("updates.check")) { updates.checkNow() }
                        .litheButtonStyle()
                }
                news
            } else {
                Text(L10n.t("updates.localBuild"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, LitheDesign.s)
                news
            }
        }
    }

    private var news: some View {
        LitheSettingRow(L10n.t("news.title", AppVersion.short)) {
            Button(L10n.t("news.show")) { LitheWindow.showNews() }
                .litheButtonStyle()
        }
    }

    private var lastCheck: String? {
        updates.lastCheck.map {
            L10n.t("updates.lastCheck", $0.formatted(.relative(presentation: .named)))
        }
    }
}

/// The whole setup as one file, out and in.
private struct TransferCard: View {

    @State private var incoming: SettingsTransfer.Incoming?
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        LitheCard(L10n.t("transfer.title"), symbol: "square.and.arrow.up.on.square", footer: L10n.t("transfer.help")) {
            LitheSettingRow(L10n.t("transfer.export")) {
                Button(L10n.t("transfer.export.button")) { run { try SettingsTransfer.export().map { _ in L10n.t("transfer.exported") } } }
                    .litheButtonStyle()
            }
            LitheSettingRow(L10n.t("transfer.import")) {
                Button(L10n.t("transfer.import.button")) {
                    run {
                        incoming = try SettingsTransfer.choose()
                        return nil
                    }
                }
                .litheButtonStyle()
            }
            if let incoming {
                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Text(L10n.t("transfer.confirm.title", incoming.fileName))
                        .font(LitheDesign.headingFont)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(L10n.t("transfer.confirm.body", incoming.archive.appVersion)).litheFootnote()
                    HStack(spacing: LitheDesign.s) {
                        Button(L10n.t("transfer.confirm.replace")) {
                            run {
                                try SettingsTransfer.apply(incoming)
                                return nil
                            }
                        }
                        .litheButtonStyle(prominent: true)
                        Button(L10n.t("save.cancel")) { self.incoming = nil }
                            .litheButtonStyle()
                    }
                }
                .padding(.vertical, LitheDesign.s)
            }
            if let message {
                Label(message, systemImage: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(failed ? LitheTone.warn.color : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    private func run(_ work: () throws -> String?) {
        do {
            message = try work()
            failed = false
        } catch {
            message = (error as? SettingsTransfer.Failure)?.message ?? error.localizedDescription
            failed = true
        }
    }
}
