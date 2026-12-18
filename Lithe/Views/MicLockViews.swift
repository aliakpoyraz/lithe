import SwiftUI
import LitheUI

/// The Sound page's two additions — the microphone lock and the headsets —
/// behind one name, so the page itself gains a single line.
struct MicLockAndHeadsetSections: View {
    var body: some View {
        MicLockSection()
        HeadsetsSection()
    }
}

/// Settings for keeping the input on the preferred microphone.
struct MicLockSection: View {

    private let lock = MicLockService.shared
    private let audio = AudioService.shared

    var body: some View {
        LitheCard(L10n.t("micLock.title"), symbol: "mic.badge.plus", footer: L10n.t("micLock.help")) {
            LitheToggleRow(
                L10n.t("micLock.toggle"),
                hint: L10n.t("micLock.toggle.detail"),
                isOn: Binding(get: { lock.isEnabled }, set: { lock.setEnabled($0) })
            )

            LitheSettingRow(L10n.t("micLock.preferred")) {
              Picker("", selection: Binding(
                get: { lock.preferredUID },
                set: { lock.setPreferredUID($0) }
              )) {
                Text(L10n.t(lock.hasBuiltInMicrophone ? "micLock.preferred.builtIn" : "micLock.preferred.builtInMissing"))
                    .tag("")
                // The built-in one is the automatic choice above; listing it
                // again by name would offer the same thing twice.
                ForEach(audio.inputs.filter { !AudioService.isBuiltIn($0.id) }) { device in
                    Text(device.name).tag(device.uid)
                }
                if !lock.preferredUID.isEmpty, !audio.inputs.contains(where: { $0.uid == lock.preferredUID }) {
                    Text(L10n.t("micLock.preferred.missing")).tag(lock.preferredUID)
                }
              }
              .litheMenuPicker()
              .disabled(!lock.isEnabled)
            }

            if lock.isEnabled {
                status
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if let guarded = lock.guardedDevice {
            HStack(spacing: LitheDesign.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stateText(guarded))
                        .font(LitheDesign.bodyFont)
                    if let revert = lock.lastRevert {
                        Text(L10n.t(
                            "micLock.lastRevert",
                            revert.at.formatted(date: .omitted, time: .shortened),
                            revert.from,
                            revert.to
                        ))
                        .litheFootnote()
                    }
                }
                Spacer(minLength: LitheDesign.s)
                // Turning the lock on does not yank a microphone that is in use
                // away; it acts on the next arrival. This does it now, as a pick.
                if audio.currentInput?.uid != guarded.uid {
                    Button(L10n.t("micLock.switchNow")) { audio.select(guarded, direction: .input) }
                        .litheButtonStyle()
                }
            }
        } else {
            Label(
                L10n.t(lock.preferredUID.isEmpty && !lock.hasBuiltInMicrophone
                       ? "micLock.state.noBuiltIn" : "micLock.state.waiting"),
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(LitheDesign.bodyFont)
            .foregroundStyle(LitheTone.warn.color)
        }
    }

    private func stateText(_ guarded: AudioService.Device) -> String {
        if lock.chosenUID == guarded.uid {
            return L10n.t("micLock.state.chosen", guarded.name)
        }
        return L10n.t("micLock.state.guarding", guarded.name)
    }
}

/// A small lock on the panel's microphone switch while the lock is holding the
/// input. Status, so it stays monochrome and only shows while it is true.
struct MicLockBadge: View {

    private let lock = MicLockService.shared

    var body: some View {
        if lock.guardedDevice != nil {
            Image(systemName: "lock.fill")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: LitheDesign.markSize, height: LitheDesign.markSize)
                .background(.thickMaterial, in: Circle())
                // On the round switch's upper right edge, not the column's.
                .offset(x: LitheDesign.bubbleSize / 2 - LitheDesign.xs, y: -2)
                .allowsHitTesting(false)
                .accessibilityLabel(L10n.t("micLock.badge"))
        }
    }
}
