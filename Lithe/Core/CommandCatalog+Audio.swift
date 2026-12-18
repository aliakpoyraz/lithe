import Foundation
import LitheUI

extension CommandCatalog {

    /// The microphone lock switch and one entry per headset shown in the panel,
    /// so "airpods" in the palette connects them.
    ///
    /// Only reads: the palette builds its list inside a view body, and the
    /// headset list is kept current by Bluetooth notifications anyway.
    static func audioExtraItems(finish: @escaping (String) -> Void) -> [CommandItem] {
        var items: [CommandItem] = []
        let lock = MicLockService.shared

        items.append(CommandItem(
            id: "mic-lock",
            title: L10n.t(lock.isEnabled ? "micLock.command.off" : "micLock.command.on"),
            detail: L10n.t("micLock.toggle.detail"),
            icon: "lock",
            keywords: ["mikrofon", "sabitle", "kilit", "microphone", "lock", "bluetooth", "airpods", "kalite", "quality"]
        ) {
            lock.setEnabled(!lock.isEnabled)
            finish(L10n.t(lock.isEnabled ? "micLock.feedback.on" : "micLock.feedback.off"))
        })

        let headsets = HeadsetService.shared
        for headset in headsets.visibleHeadsets {
            items.append(CommandItem(
                id: "headset-\(headset.id)",
                title: L10n.t(headset.isConnected ? "headsets.command.disconnect" : "headsets.command.connect", headset.name),
                detail: L10n.t("headsets.command.detail"),
                icon: headset.symbol,
                keywords: [headset.name, "bluetooth", "kulaklık", "headphones", "headset", "airpods", "bağlan", "connect"]
            ) {
                headsets.toggle(headset)
                finish(L10n.t(
                    headset.isConnected ? "headsets.feedback.disconnecting" : "headsets.feedback.connecting",
                    headset.name
                ))
            })
        }
        return items
    }
}
