import SwiftUI
import LitheUI

/// The virtual HiDPI switch for one display, as rows of that display's section
/// in the window. Window only: it is set once and left alone.
///
/// Absent on the built-in panel, which is Retina already, and on a display
/// mirroring something else, which is not this switch's to rearrange. On
/// Lithe's own virtual display it says what the display is.
struct VirtualHiDPIRows: View {

    @Environment(DisplayCenter.self) private var center
    let screen: ScreenInfo

    @State private var chosen: VirtualHiDPI.Size?

    private let service = VirtualDisplayService.shared

    var body: some View {
        if !VirtualDisplayService.isAvailable {
            EmptyView()
        } else if service.isVirtual(screen) {
            Text(L10n.t("vhidpi.virtualNote", service.physicalName(forVirtual: screen) ?? screen.name))
                .litheFootnote()
        } else if !screen.isBuiltIn {
            let session = service.session(for: screen)
            if session != nil || !screen.isMirrored {
                controls(session: session)
            }
        }
    }

    @ViewBuilder
    private func controls(session: VirtualDisplayService.Session?) -> some View {
        let targets = service.targets(among: center.modes(for: screen))
        let notNeeded = session == nil && targets.missing.isEmpty
        let busy = service.isBusy(screen)

        if session != nil || !targets.all.isEmpty {
            LitheSettingRow(
                L10n.t("vhidpi.title"),
                detail: session.map { "\($0.target.description) · HiDPI" },
                help: L10n.t("vhidpi.help")
            ) {
                LitheBadge(L10n.t("vhidpi.badge.experimental"), tone: .warn)
                if notNeeded { LitheBadge(L10n.t("vhidpi.badge.notNeeded")) }
            } control: {
                if busy { ProgressView().controlSize(.small) }
                if !notNeeded {
                    LitheSwitch(
                        Binding(
                            get: { session != nil },
                            set: { toggle($0, missing: targets.missing) }
                        ),
                        label: L10n.t("vhidpi.title"),
                        isEnabled: !busy && !center.isApplying
                    )
                }
            }

            if session == nil, !targets.missing.isEmpty {
                LitheSettingRow(L10n.t("vhidpi.target")) {
                    Picker("", selection: Binding(
                        get: { selection(in: targets.missing) ?? targets.missing[0] },
                        set: { chosen = $0 }
                    )) {
                        ForEach(targets.missing, id: \.self) { size in
                            Text(size.description).tag(size)
                        }
                    }
                    .litheMenuPicker()
                    .disabled(busy)
                }
            }

            if let pending = center.pendingRevert, pending.screenUUID == screen.uuid, pending.hooks != nil {
                confirmation(pending)
            }

            if let error = service.error(for: screen) {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.bad.color)
            }

            if session == nil {
                Text(L10n.t(notNeeded ? "vhidpi.notNeeded.help" : "vhidpi.help"))
                    .litheFootnote()
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    /// The same question the panel asks after a risky mode change, here because
    /// this is where the switch was flipped.
    private func confirmation(_ pending: DisplayCenter.PendingRevert) -> some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            Label(L10n.t("revert.title"), systemImage: "exclamationmark.triangle.fill")
                .font(LitheDesign.headingFont)
                .foregroundStyle(LitheTone.warn.color)
            Text(L10n.t("revert.body", pending.screenName, pending.applied.summary, pending.secondsLeft))
                .litheFootnote()
            HStack {
                Button(L10n.t("revert.keep")) { center.confirmPendingMode() }
                    .litheButtonStyle(prominent: true)
                Button(L10n.t("revert.undo")) { Task { await center.revertPendingMode() } }
                    .litheButtonStyle()
            }
        }
        .padding(.vertical, LitheDesign.s)
    }

    private func selection(in missing: [VirtualHiDPI.Size]) -> VirtualHiDPI.Size? {
        if let chosen, missing.contains(chosen) { return chosen }
        return missing.first
    }

    private func toggle(_ on: Bool, missing: [VirtualHiDPI.Size]) {
        Task {
            if on {
                guard let target = selection(in: missing) else { return }
                await service.turnOn(screen, target: target)
            } else {
                await service.turnOff(screen)
            }
        }
    }
}
