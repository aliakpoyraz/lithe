import AppKit
import SwiftUI
import LitheUI

/// When this Mac sleeps and when it does not: staying awake, presenting, and
/// the timer that ends the day.
struct PowerPage: View {

    private let caffeine = CaffeineService.shared
    private let presentation = PresentationMode.shared
    private let timer = PowerTimer.shared

    var body: some View {
        LitheCardGrid {
            LitheCard(
                L10n.t("caffeine"),
                symbol: "cup.and.saucer.fill",
                footer: caffeine.keepsAwakeWithLidClosed ? L10n.t("lid.heat") : nil
            ) {
                LitheToggleRow(
                    L10n.t("caffeine.now"),
                    detail: caffeineValue,
                    help: L10n.t("caffeine.help"),
                    isOn: Binding(get: { caffeine.isActive }, set: { _ in caffeine.toggle() })
                )

                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Text(L10n.t("caffeine.span"))
                        .font(LitheDesign.bodyFont)
                    LitheCapsulePicker(
                        selection: Binding(get: { caffeine.span }, set: { caffeine.span = $0 }),
                        options: CaffeineService.Span.allCases.map { span in
                            .init(span, title: span.minutes.map { L10n.t("caffeine.minutes", $0) } ?? L10n.t("caffeine.indefinite"))
                        }
                    )
                    // Fixed when the assertion is taken; changing it means taking
                    // a new one.
                    .disabled(caffeine.isActive)
                }
                .padding(.vertical, LitheDesign.s)

                LitheToggleRow(L10n.t("caffeine.display"), isOn: Binding(
                    get: { caffeine.keepsDisplayAwake },
                    set: { caffeine.keepsDisplayAwake = $0 }
                ))

                LidAwakeRows()
            }

            LitheCard(L10n.t("presentation"), symbol: "rectangle.on.rectangle", footer: L10n.t("presentation.help")) {
                LitheToggleRow(L10n.t("presentation.on"), isOn: Binding(
                    get: { presentation.isOn },
                    set: { _ in presentation.toggle() }
                ))
                LitheToggleRow(L10n.t("presentation.blackout"), isOn: Binding(
                    get: { presentation.blacksOutOtherScreens },
                    set: { presentation.blacksOutOtherScreens = $0 }
                ))
            }

            LitheCard(L10n.t("timer"), symbol: "timer") {
                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Text(L10n.t("timer.ending"))
                        .font(LitheDesign.bodyFont)
                    LitheCapsulePicker(
                        selection: Binding(get: { timer.ending }, set: { timer.ending = $0 }),
                        options: PowerTimer.Ending.allCases.map { .init($0, title: $0.label) }
                    )
                    .disabled(timer.isArmed)
                }
                .padding(.vertical, LitheDesign.s)

                LitheSettingRow(L10n.t("timer.minutes", timer.minutes)) {
                    LitheStepper(
                        "\(timer.minutes)",
                        canDecrement: !timer.isArmed && timer.minutes > 5,
                        canIncrement: !timer.isArmed && timer.minutes < 240,
                        decrement: { timer.minutes = max(timer.minutes - 5, 5) },
                        increment: { timer.minutes = min(timer.minutes + 5, 240) }
                    )
                }

                LitheSettingRow(timerValue ?? "") {
                    if timer.isArmed {
                        Button(L10n.t("timer.cancel")) { timer.cancel() }
                            .litheButtonStyle()
                    } else {
                        Button(L10n.t("timer.arm")) { timer.arm() }
                            .litheButtonStyle(prominent: true)
                    }
                }
            }

            LitheCard(L10n.t("caffeine.rule"), symbol: "app.badge.checkmark", footer: L10n.t("caffeine.rule.help")) {
                ForEach(caffeine.watchedApps, id: \.self) { bundleID in
                    LitheSettingRow(caffeine.appName(bundleID)) {
                        LitheIconButton(systemName: "minus.circle", help: L10n.t("caffeine.rule")) {
                            caffeine.watchedApps.removeAll { $0 == bundleID }
                        }
                    }
                }
                Button(L10n.t("caffeine.rule.add"), systemImage: "plus") { pickApp() }
                    .litheButtonStyle()
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier,
              !caffeine.watchedApps.contains(bundleID)
        else { return }
        caffeine.watchedApps.append(bundleID)
    }

    private var caffeineValue: String? {
        guard caffeine.isActive else { return nil }
        if caffeine.heldByRule { return L10n.t("caffeine.byRule") }
        guard let minutes = caffeine.remainingMinutes else { return L10n.t("caffeine.untilOff") }
        return L10n.t("caffeine.remaining", minutes)
    }

    private var timerValue: String? {
        guard let minutes = timer.remainingMinutes else { return nil }
        return L10n.t("timer.remaining", minutes, timer.ending.label)
    }
}
