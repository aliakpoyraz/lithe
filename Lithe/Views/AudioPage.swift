import SwiftUI
import LitheUI

/// Sound: which speakers, which microphone, how loud, and the mute the system
/// itself does not offer.
struct AudioPage: View {

    private let audio = AudioService.shared

    var body: some View {
        LitheCardGrid {
            if audio.outputs.isEmpty && audio.inputs.isEmpty {
                LitheCard {
                    Text(L10n.t("audio.none"))
                        .font(LitheDesign.bodyFont)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, LitheDesign.s)
                }
                .litheFullWidth()
            } else {
                LitheCard(L10n.t("audio.output"), symbol: "speaker.wave.2.fill") {
                    LitheSettingRow(L10n.t("audio.device")) {
                        devicePicker(audio.outputs, selection: audio.currentOutput) {
                            audio.select($0, direction: .output)
                        }
                    }
                    LitheSlider(
                        value: Binding(get: { audio.volume * 100 }, set: { audio.volume = $0 / 100 }),
                        in: 0...100,
                        symbol: audio.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        label: L10n.t("audio.output"),
                        valueText: "\(Int((audio.volume * 100).rounded()))",
                        isEnabled: audio.currentOutput != nil
                    )
                    .frame(minHeight: LitheDesign.rowHeight)
                }

                LitheCard(L10n.t("audio.input"), symbol: "mic.fill", footer: L10n.t("audio.memory.help")) {
                    LitheSettingRow(L10n.t("audio.device")) {
                        devicePicker(audio.inputs, selection: audio.currentInput) {
                            audio.select($0, direction: .input)
                        }
                    }
                    LitheSlider(
                        value: Binding(get: { audio.inputVolume * 100 }, set: { audio.inputVolume = $0 / 100 }),
                        in: 0...100,
                        symbol: audio.isInputMuted ? "mic.slash.fill" : "mic.fill",
                        label: L10n.t("audio.input"),
                        valueText: "\(Int((audio.inputVolume * 100).rounded()))",
                        isEnabled: audio.canSetInputVolume && !audio.isInputMuted
                    )
                    .frame(minHeight: LitheDesign.rowHeight)
                    LitheToggleRow(
                        L10n.t("audio.mute"),
                        detail: HotkeyService.shared.label(for: .muteInput),
                        help: L10n.t("audio.mute.help"),
                        isOn: Binding(get: { audio.isInputMuted }, set: { audio.setInputMuted($0) }),
                        isEnabled: audio.currentInput != nil
                    )
                }

                MicLockAndHeadsetSections()

                Group {
                    if #available(macOS 14.2, *) {
                        AppAudioMixerSection()
                    } else {
                        LitheCard(L10n.t("mixer.title"), symbol: "slider.horizontal.3") {
                            Text(L10n.t("mixer.unsupported"))
                                .font(LitheDesign.bodyFont)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, LitheDesign.s)
                        }
                    }
                }
                .litheFullWidth()
            }
        }
    }

    /// A menu rather than a row per device: the list is as long as whatever is
    /// plugged in, and a page that grows a line every time a pair of headphones
    /// appears is a page that jumps around under the pointer.
    private func devicePicker(
        _ devices: [AudioService.Device],
        selection: AudioService.Device?,
        select: @escaping (AudioService.Device) -> Void
    ) -> some View {
        Picker("", selection: Binding(
            get: { selection?.id },
            set: { id in devices.first { $0.id == id }.map(select) }
        )) {
            if selection == nil {
                Text(L10n.t("audio.none.short")).tag(AudioService.Device.ID?.none)
            }
            ForEach(devices) { device in
                Text(device.name).tag(Optional(device.id))
            }
        }
        .litheMenuPicker()
        .disabled(devices.isEmpty)
    }
}
