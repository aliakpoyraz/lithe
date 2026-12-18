import AppKit
import SwiftUI
import LitheUI

/// How the desktop behaves: where windows go, where the Dock lives, how the
/// wheel scrolls, and the `defaults` flags people keep in a notes file.
struct DesktopPage: View {

    private let dockLock = DockLockService.shared

    @State private var ejectMessage: String?
    // Plain defaults, filled in by `refreshTweakState` once the page is up. A
    // `@State` default is evaluated every time the view struct is built, so
    // reading the real values here meant reading them on every redraw.
    @State private var showsHiddenFiles = false
    @State private var showsAllExtensions = false
    @State private var screenshotShadow = true
    @State private var dockIsInstant = false
    @State private var screenshotFormat = "png"
    @State private var screenshotFolder = URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")

    var body: some View {
        LitheCardGrid {
            LitheCard(L10n.t("windows"), symbol: "macwindow", footer: L10n.t("windows.help")) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: LitheDesign.tileMinWidth), spacing: LitheDesign.s)],
                    spacing: LitheDesign.s
                ) {
                    ForEach(windowSlots, id: \.title) { slot in
                        PlacementTile(slot: slot)
                    }
                }
                .padding(.vertical, LitheDesign.s)
            }
            .litheFullWidth()

            LitheCard("Dock", symbol: "dock.rectangle", footer: L10n.t("tweaks.dockLock.help")) {
                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Text(L10n.t("tweaks.dockLock"))
                        .font(LitheDesign.bodyFont)
                    LitheCapsulePicker(
                        selection: Binding(get: { dockLock.mode }, set: { dockLock.mode = $0 }),
                        options: DockLockService.Mode.allCases.map {
                            .init($0, title: L10n.t("dock.mode.\($0.rawValue)"))
                        }
                    )
                }
                .padding(.vertical, LitheDesign.s)
                if dockLock.isEnabled && !dockLock.isTrusted {
                    LitheSettingRow(L10n.t("home.state.needsPermission")) {
                        Button(L10n.t("scroll.permission.grant")) { dockLock.requestPermission() }
                            .litheButtonStyle()
                    }
                    .foregroundStyle(LitheTone.warn.color)
                }
                LitheToggleRow(L10n.t("tweaks.instantDock"), isOn: Binding(
                    get: { dockIsInstant },
                    set: {
                        dockIsInstant = $0
                        SystemTweaks.dockIsInstant = $0
                    }
                ))
            }

            MouseSection()

            LitheCard(L10n.t("tweaks"), symbol: "switch.2", footer: L10n.t("tweaks.help")) {
                LitheToggleRow(L10n.t("tweaks.hiddenFiles"), isOn: Binding(
                    get: { showsHiddenFiles },
                    set: {
                        showsHiddenFiles = $0
                        SystemTweaks.showsHiddenFiles = $0
                    }
                ))
                LitheToggleRow(L10n.t("tweaks.extensions"), isOn: Binding(
                    get: { showsAllExtensions },
                    set: {
                        showsAllExtensions = $0
                        SystemTweaks.showsAllExtensions = $0
                    }
                ))
                LitheToggleRow(L10n.t("tweaks.screenshotShadow"), isOn: Binding(
                    get: { screenshotShadow },
                    set: {
                        screenshotShadow = $0
                        SystemTweaks.screenshotShadow = $0
                    }
                ))
                LitheSettingRow(L10n.t("tweaks.screenshotFormat")) {
                    Picker("", selection: Binding(
                        get: { screenshotFormat },
                        set: {
                            screenshotFormat = $0
                            SystemTweaks.screenshotFormat = $0
                        }
                    )) {
                        ForEach(["png", "jpg", "heic", "pdf", "tiff"], id: \.self) { format in
                            Text(format.uppercased()).tag(format)
                        }
                    }
                    .litheMenuPicker()
                }
                LitheSettingRow(L10n.t("tweaks.screenshotFolder")) {
                    Button(screenshotFolder.lastPathComponent) { pickScreenshotFolder() }
                        .litheButtonStyle()
                }
            }

            LitheCard(L10n.t("disks"), symbol: "externaldrive") {
                let volumes = DiskService.ejectable()
                if !volumes.isEmpty {
                    Button(L10n.t("disks.ejectAll")) {
                        let failed = DiskService.ejectAll()
                        ejectMessage = failed.isEmpty
                            ? L10n.t("disks.ejected")
                            : L10n.t("disks.busy", failed.joined(separator: ", "))
                    }
                    .litheButtonStyle()
                }
            } content: {
                let volumes = DiskService.ejectable()
                if volumes.isEmpty {
                    Text(L10n.t("disks.none"))
                        .font(LitheDesign.bodyFont)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, LitheDesign.s)
                } else {
                    ForEach(volumes) { volume in
                        Label(volume.name, systemImage: "externaldrive")
                            .font(LitheDesign.bodyFont)
                            .frame(minHeight: LitheDesign.navRowHeight)
                    }
                }
                if let ejectMessage {
                    Text(ejectMessage)
                        .litheFootnote()
                        .padding(.vertical, LitheDesign.s)
                }
            }
        }
        .onAppear(perform: refreshTweakState)
    }

    fileprivate struct WindowSlot {
        let title: String
        let symbol: String
        let slot: WindowService.Slot
        let hotkey: HotkeyService.Action
    }

    private var windowSlots: [WindowSlot] {
        [
            WindowSlot(title: L10n.t("windows.left"), symbol: "rectangle.lefthalf.filled", slot: .left, hotkey: .tileLeft),
            WindowSlot(title: L10n.t("windows.right"), symbol: "rectangle.righthalf.filled", slot: .right, hotkey: .tileRight),
            WindowSlot(title: L10n.t("windows.full"), symbol: "rectangle.fill", slot: .full, hotkey: .tileFull),
            WindowSlot(title: L10n.t("windows.top"), symbol: "rectangle.tophalf.filled", slot: .top, hotkey: .tileTop),
            WindowSlot(title: L10n.t("windows.bottom"), symbol: "rectangle.bottomhalf.filled", slot: .bottom, hotkey: .tileBottom),
            WindowSlot(title: L10n.t("windows.center"), symbol: "rectangle.center.inset.filled", slot: .center, hotkey: .tileCenter),
        ]
    }

    private func pickScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        screenshotFolder = url
        SystemTweaks.setScreenshotFolder(url)
    }

    private func refreshTweakState() {
        showsHiddenFiles = SystemTweaks.showsHiddenFiles
        showsAllExtensions = SystemTweaks.showsAllExtensions
        screenshotShadow = SystemTweaks.screenshotShadow
        dockIsInstant = SystemTweaks.dockIsInstant
        screenshotFormat = SystemTweaks.screenshotFormat
        screenshotFolder = SystemTweaks.screenshotFolder
    }
}

/// One place a window can go: a small picture of it, its name and its
/// shortcut, on a recessed tile.
private struct PlacementTile: View {

    let slot: DesktopPage.WindowSlot
    @State private var hovering = false

    var body: some View {
        Button {
            WindowService.place(slot.slot)
        } label: {
            VStack(spacing: LitheDesign.xs) {
                Image(systemName: slot.symbol)
                    .font(LitheDesign.bubbleSymbolFont)
                    .foregroundStyle(Color.accentColor)
                Text(slot.title)
                    .font(LitheDesign.smallFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(HotkeyService.shared.label(for: slot.hotkey))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, LitheDesign.m)
            .background(
                Color.primary.opacity(hovering ? 0.11 : 0.06),
                in: RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(slot.title)
    }
}
