import NetworkKit
import SwiftUI
import LitheUI

/// What is going on without anybody having pressed anything, in one line at the
/// top of the panel. Only what no lit button below already says: until when,
/// and because of what. Absent while there is nothing to tell.
struct PanelStatusLine: View {

    private let caffeine = CaffeineService.shared
    private let timer = PowerTimer.shared
    private let schedule = ScheduleService.shared
    /// Redraws the line when the engine starts or stops.
    @StateObject private var dpi = BypassStatus()

    var body: some View {
        let parts = parts
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(LitheDesign.captionFont.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, LitheDesign.s)
        }
    }

    private var parts: [String] {
        var parts: [String] = []
        if caffeine.isActive {
            if let end = caffeine.endsAt {
                parts.append(L10n.t("status.awake.until", clock(end)))
            } else if caffeine.heldByRule {
                parts.append(L10n.t("status.awake.rule"))
            }
        }
        if let fires = timer.firesAt {
            parts.append(L10n.t("status.timer", timer.ending.label, clock(fires)))
        }
        if schedule.isRunning { parts.append(L10n.t("status.schedule")) }
        if dpi.isActive, !Bypass.activeRules.isEmpty {
            parts.append(L10n.t("status.dpi", Bypass.activeRules.joined(separator: ", ")))
        }
        return parts
    }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// The profiles saved for the displays that are connected, as buttons. The lit
/// one is how things are now.
struct PanelProfiles: View {

    @Environment(DisplayCenter.self) private var center
    let say: (String) -> Void

    var body: some View {
        let matching = center.profiles.profiles(for: center.setKey)
        if !matching.isEmpty {
            LitheFlow {
                ForEach(matching) { profile in
                    let isOn = center.matchesCurrentState(profile)
                    Button {
                        Task {
                            let ok = await center.apply(profile)
                            say(L10n.t(ok ? "home.feedback.sceneApplied" : "home.feedback.sceneFailed", profile.name))
                        }
                    } label: {
                        Text(profile.name).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .litheChip(isOn: isOn)
                    .disabled(center.isApplying)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, LitheDesign.xs)
        }
    }
}
