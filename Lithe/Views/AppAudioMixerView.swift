import AppKit
import SwiftUI
import LitheUI

/// Per-app volume and routing, as a section of the Sound form.
@available(macOS 14.2, *)
struct AppAudioMixerSection: View {
    private let mixer = AppAudioMixer.shared

    var body: some View {
        LitheCard(L10n.t("mixer.title"), symbol: "slider.horizontal.3") {
            HStack(spacing: LitheDesign.xs) {
                Button(L10n.t("mixer.reset")) { mixer.resetAll() }
                    .litheButtonStyle()
                LitheIconButton(systemName: "arrow.clockwise", help: L10n.t("mixer.refresh")) { mixer.refresh() }
            }
        } content: {
            if mixer.processes.isEmpty {
                Text(L10n.t("mixer.empty.detail"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, LitheDesign.s)
            } else {
                ForEach(mixer.processes) { process in
                    MixerProcessRow(process: process)
                        .padding(.vertical, LitheDesign.s)
                }
            }

            if let message = mixer.statusMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.warn.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, LitheDesign.s)
            }
        }
        // Metering taps every app that is playing, so it only runs while someone
        // is looking at the meters.
        .onAppear {
            mixer.start()
            mixer.setMonitoring(true)
        }
        .onDisappear { mixer.setMonitoring(false) }
    }
}

@available(macOS 14.2, *)
private struct MixerProcessRow: View {
    let process: AppAudioMixer.Process
    private let mixer = AppAudioMixer.shared
    private let audio = AudioService.shared

    var body: some View {
        let level = mixer.level(for: process)
        HStack(spacing: LitheDesign.m) {
            Image(nsImage: process.icon)
                .resizable()
                .scaledToFit()
                .frame(width: LitheDesign.appIconSize, height: LitheDesign.appIconSize)

            VStack(alignment: .leading, spacing: 1) {
                Text(process.name)
                    .font(LitheDesign.bodyFont)
                    .lineLimit(1)
                outputPicker
            }
            .frame(width: LitheDesign.labelColumn, alignment: .leading)

            VStack(spacing: LitheDesign.xs) {
                LitheSlider(
                    value: Binding(
                        get: { mixer.level(for: process) * 100 },
                        set: { mixer.setLevel($0 / 100, for: process) }
                    ),
                    in: 0...100,
                    symbol: level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    label: process.name,
                    valueText: "\(Int((level * 100).rounded()))"
                )
                MeterBar(value: mixer.meter(for: process), isMuted: level == 0)
                    .padding(.leading, LitheDesign.sliderLeading)
                    .padding(.trailing, LitheDesign.sliderTrailing)
            }

            Button { mixer.toggleMute(for: process) } label: {
                Image(systemName: level == 0 ? "speaker.slash" : "speaker")
            }
            .buttonStyle(.borderless)
            .help(level == 0 ? L10n.t("mixer.unmute") : L10n.t("mixer.mute"))
        }
    }

    /// Where this one app plays. "System" means it follows whatever everything
    /// else is doing, which is what almost every app should stay on.
    private var outputPicker: some View {
        Picker("", selection: Binding(
            get: { mixer.deviceUID(for: process) ?? "" },
            set: { mixer.setDevice($0.isEmpty ? nil : $0, for: process) }
        )) {
            Text(L10n.t("mixer.device.system")).tag("")
            ForEach(audio.outputs) { device in
                Text(device.name).tag(device.uid)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }
}

/// A peak meter. Deliberately not a level readout: the point is to answer "which
/// of these is the one making noise?" at a glance.
private struct MeterBar: View {
    let value: Double
    let isMuted: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                Capsule()
                    .fill(isMuted ? LitheTone.bad.color.opacity(0.5) : Color.accentColor)
                    .frame(width: max(0, min(1, value)) * geometry.size.width)
                    .animation(.linear(duration: 0.06), value: value)
            }
        }
        .frame(height: LitheDesign.xs - 1)
    }
}
