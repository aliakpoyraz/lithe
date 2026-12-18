import SwiftUI
import LitheUI

/// Paired headphones in the panel, one click from connected.
///
/// Before the Bluetooth permission is decided, a single row offers to ask for
/// it; once it is refused, or when nothing is paired, the panel shows nothing.
struct HeadsetsPanelSection: View {

    /// Beyond this the panel stops being a remote and becomes a list.
    private static let limit = 3

    private let service = HeadsetService.shared

    var body: some View {
        switch service.access {
        case .undecided:
            permissionRow
        case .denied:
            EmptyView()
        case .allowed:
            let shown = Array(service.visibleHeadsets.prefix(Self.limit))
            if !shown.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, headset in
                        if index > 0 { LitheDivider() }
                        HeadsetRow(headset: headset)
                    }
                }
                .litheGroup()
                .clipShape(RoundedRectangle(cornerRadius: LitheDesign.groupRadius, style: .continuous))
                // Battery levels move while the panel is closed.
                .onAppear { service.refresh() }
            }
        }
    }

    private var permissionRow: some View {
        HStack(spacing: LitheDesign.s) {
            Image(systemName: "headphones")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text(L10n.t("headsets.panel.permission"))
                .font(LitheDesign.captionFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("headsets.permission.request")) { service.requestAccess() }
                .buttonStyle(.borderless)
                .font(LitheDesign.captionFont)
        }
        .litheRowPadding()
        .litheGroup()
    }
}

private struct HeadsetRow: View {

    let headset: HeadsetService.Headset

    private let service = HeadsetService.shared
    @State private var hovering = false

    var body: some View {
        Button {
            service.toggle(headset)
        } label: {
            HStack(spacing: LitheDesign.s) {
                Image(systemName: headset.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(headset.isConnected ? Color.white : Color.primary)
                    .frame(width: LitheDesign.xl, height: LitheDesign.xl)
                    .background(
                        headset.isConnected ? AnyShapeStyle(LitheTone.accent.color) : AnyShapeStyle(LitheDesign.wash),
                        in: Circle()
                    )
                Text(headset.name)
                    .font(LitheDesign.bodyFont)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: LitheDesign.s)
                Text(statusText)
                    .font(LitheDesign.captionFont.monospacedDigit())
                    .foregroundStyle(hasFailed ? LitheTone.warn.color : Color.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, LitheDesign.m)
            .padding(.vertical, LitheDesign.xs)
            .background(Color.primary.opacity(hovering ? 0.05 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(service.activity[headset.id] != nil)
        .help(L10n.t(headset.isConnected ? "headsets.disconnect" : "headsets.connect.help"))
        .accessibilityLabel(headset.name)
        .accessibilityValue(statusText)
        .accessibilityAddTraits(headset.isConnected ? [.isButton, .isSelected] : .isButton)
    }

    private var hasFailed: Bool {
        service.failed.contains(headset.id)
    }

    private var statusText: String {
        switch service.activity[headset.id] {
        case .connecting: return L10n.t("headsets.state.connecting")
        case .disconnecting: return L10n.t("headsets.state.disconnecting")
        case nil: break
        }
        if hasFailed { return L10n.t("headsets.state.failed") }
        guard headset.isConnected else { return "" }
        return headset.battery.map { L10n.t("headsets.state.battery", $0) } ?? L10n.t("headsets.state.connected")
    }
}

/// Which headsets the panel shows, and the permission they need.
struct HeadsetsSection: View {

    private let service = HeadsetService.shared

    var body: some View {
        LitheCard(L10n.t("headsets.title"), symbol: "headphones", footer: L10n.t("headsets.help")) {
            switch service.access {
            case .undecided:
                LitheSettingRow(L10n.t("headsets.permission.needed")) {
                    Button(L10n.t("headsets.permission.request")) { service.requestAccess() }
                        .litheButtonStyle()
                }
            case .denied:
                LitheSettingRow(L10n.t("headsets.permission.denied")) {
                    Button(L10n.t("headsets.permission.open")) { HeadsetService.openPrivacySettings() }
                        .litheButtonStyle()
                }
                .foregroundStyle(LitheTone.warn.color)
            case .allowed:
                if service.headsets.isEmpty {
                    Text(L10n.t("headsets.empty"))
                        .font(LitheDesign.bodyFont)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, LitheDesign.s)
                } else {
                    ForEach(service.headsets) { headset in
                        HStack(spacing: LitheDesign.m) {
                            Image(systemName: headset.symbol)
                                .font(LitheDesign.symbolFont)
                                .foregroundStyle(headset.isConnected ? Color.accentColor : Color.secondary)
                                .frame(width: LitheDesign.iconColumn)
                            LitheToggleRow(
                                headset.name,
                                detail: L10n.t(headset.isConnected ? "headsets.state.connected" : "headsets.state.disconnected"),
                                isOn: Binding(
                                    get: { service.isShown(headset) },
                                    set: { service.setShown($0, for: headset) }
                                )
                            )
                        }
                    }
                }
                LitheSettingRow(L10n.t("hotkey.toggleHeadset")) {
                    Text(HotkeyService.shared.label(for: .toggleHeadset))
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { service.activateIfAllowed() }
    }
}
