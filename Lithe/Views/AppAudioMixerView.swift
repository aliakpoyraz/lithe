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

/// What opens under the panel's volume slider, the way Control Center's sound
/// slider opens to its details: where the sound goes, then how loud each app
/// playing is. Sending one app to other speakers is set once and left, so
/// here it is a right-click on the app's row; the window keeps the full card.
struct SoundPanelDetails: View {

    /// Called after the output changes, for the panel's confirmation line.
    let onSelectOutput: (AudioService.Device) -> Void

    private let audio = AudioService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(L10n.t("audio.output"))
            ForEach(audio.outputs) { device in
                outputRow(device)
            }
            if audio.outputs.isEmpty {
                Text(L10n.t("audio.none.short"))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                    .litheRowPadding()
            }

            if #available(macOS 14.2, *) {
                LitheDivider()
                heading(L10n.t("mixer.panel.apps"))
                AppAudioMixerPanelRows()
            }

            LitheDivider()
            HStack {
                Spacer(minLength: 0)
                Button(L10n.t("panel.allSettings")) { LitheWindow.show(.audio) }
                    .buttonStyle(.borderless)
                    .font(LitheDesign.smallFont.weight(.semibold))
            }
            .litheRowPadding()
        }
        .litheGroup()
        .clipShape(RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous))
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(LitheDesign.captionFont.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, LitheDesign.m)
            .padding(.top, LitheDesign.s)
    }

    /// One row per device rather than a menu: there are rarely more than a
    /// few, and the one in use is the tick, readable without opening anything.
    private func outputRow(_ device: AudioService.Device) -> some View {
        let isCurrent = device.id == audio.currentOutput?.id
        return Button {
            audio.select(device, direction: .output)
            onSelectOutput(device)
        } label: {
            HStack(spacing: LitheDesign.s) {
                Image(systemName: "hifispeaker")
                    .font(LitheDesign.symbolFont)
                    .foregroundStyle(.secondary)
                    .frame(width: LitheDesign.xl)
                Text(device.name)
                    .font(LitheDesign.bodyFont)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: LitheDesign.s)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(LitheDesign.symbolFont.weight(.semibold))
                        .foregroundStyle(LitheTone.accent.color)
                }
            }
            .litheRowPadding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The apps half of the panel's sound details: a level, a meter and a mute
/// for each app that is playing.
@available(macOS 14.2, *)
private struct AppAudioMixerPanelRows: View {

    /// Beyond this the panel stops being a remote and becomes a list.
    private static let limit = 5

    private let mixer = AppAudioMixer.shared

    var body: some View {
        let shown = Array(mixer.processes.prefix(Self.limit))
        let more = mixer.processes.count - shown.count
        VStack(alignment: .leading, spacing: 0) {
            if shown.isEmpty {
                Text(L10n.t("mixer.empty.detail"))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .litheRowPadding()
            } else {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, process in
                    if index > 0 { LitheDivider() }
                    PanelMixerRow(process: process)
                        .litheRowPadding()
                }
            }

            if more > 0 {
                Text(L10n.t("mixer.panel.more", more))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                    .litheRowPadding()
            }

            if let message = mixer.statusMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.warn.color)
                    .lineLimit(3)
                    .litheRowPadding()
            }
        }
        // The meters tap every app that is playing, so they run only while
        // this is open.
        .onAppear { mixer.setMonitoring(true) }
        .onDisappear { mixer.setMonitoring(false) }
    }
}

@available(macOS 14.2, *)
private struct PanelMixerRow: View {
    let process: AppAudioMixer.Process
    private let mixer = AppAudioMixer.shared
    private let audio = AudioService.shared

    var body: some View {
        let level = mixer.level(for: process)
        HStack(spacing: LitheDesign.s) {
            Image(nsImage: process.icon)
                .resizable()
                .scaledToFit()
                .frame(width: LitheDesign.xl, height: LitheDesign.xl)
                .opacity(level == 0 ? 0.45 : 1)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: LitheDesign.xs) {
                    Text(process.name)
                        .font(LitheDesign.captionFont.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: LitheDesign.xs)
                    // Only when the app has been sent somewhere of its own:
                    // following the system is the normal case and says nothing.
                    if let device = mixer.deviceName(for: process) {
                        Label(device, systemImage: "hifispeaker")
                            .font(LitheDesign.captionFont)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                LitheSlider(
                    value: Binding(
                        get: { mixer.level(for: process) * 100 },
                        set: { mixer.setLevel($0 / 100, for: process) }
                    ),
                    in: 0...100,
                    symbol: nil,
                    label: process.name,
                    valueText: "\(Int((level * 100).rounded()))"
                )
                MeterBar(value: mixer.meter(for: process), isMuted: level == 0)
                    .padding(.trailing, LitheDesign.sliderTrailing)
            }

            Button { mixer.toggleMute(for: process) } label: {
                Image(systemName: level == 0 ? "speaker.slash.fill" : "speaker.fill")
                    .font(LitheDesign.symbolFont)
                    .foregroundStyle(level == 0 ? AnyShapeStyle(LitheTone.bad.color) : AnyShapeStyle(.secondary))
                    .frame(width: LitheDesign.iconColumn, height: LitheDesign.iconColumn)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(level == 0 ? L10n.t("mixer.unmute") : L10n.t("mixer.mute"))
        }
        .contentShape(Rectangle())
        .help(L10n.t("mixer.panel.route.help"))
        .contextMenu {
            Picker(L10n.t("audio.output"), selection: Binding(
                get: { mixer.deviceUID(for: process) ?? "" },
                set: { mixer.setDevice($0.isEmpty ? nil : $0, for: process) }
            )) {
                Text(L10n.t("mixer.device.system")).tag("")
                ForEach(audio.outputs) { device in
                    Text(device.name).tag(device.uid)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button(level == 0 ? L10n.t("mixer.unmute") : L10n.t("mixer.mute")) {
                mixer.toggleMute(for: process)
            }
        }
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
