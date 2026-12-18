import AppKit
import SwiftUI
import UpkeepKit
import LitheUI

/// Upkeep: how full the disk is and what could go, then four ways in — the
/// size tree, cleaning, uninstalling and repairs. The one picked opens in
/// place under the tiles, in a card of a fixed height that scrolls inside.
struct UpkeepPage: View {

    enum Mode: String, CaseIterable, Identifiable {
        case disk, clean, uninstall, repair
        var id: String { rawValue }
        var title: String { L10n.t("upkeep.tab.\(rawValue)") }
        var symbol: String {
            switch self {
            case .disk: return "internaldrive"
            case .clean: return "sparkles"
            case .uninstall: return "trash"
            case .repair: return "wrench.and.screwdriver"
            }
        }
    }

    @AppStorage("upkeepMode") private var mode: Mode = .disk
    @ObservedObject private var disk = Upkeep.disk
    @ObservedObject private var cleanup = Upkeep.cleanup
    @ObservedObject private var uninstall = Upkeep.uninstall
    @ObservedObject private var optimize = Upkeep.optimize
    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.l) {
            UpkeepSummaryCard()

            // Four in a row while they fit, two by two when they do not.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: LitheDesign.m) {
                    ForEach(Mode.allCases) { tile($0).frame(minWidth: LitheDesign.tileWideWidth) }
                }
                Grid(horizontalSpacing: LitheDesign.m, verticalSpacing: LitheDesign.m) {
                    GridRow { tile(.disk); tile(.clean) }
                    GridRow { tile(.uninstall); tile(.repair) }
                }
            }

            // Each mode carries its own scroll view, inside a card of fixed
            // height; see `LithePage`.
            Group {
                switch mode {
                case .disk: DiskAnalysisView()
                case .clean: CleanupView()
                case .uninstall: UninstallView()
                case .repair: RepairsView()
                }
            }
            .padding(LitheDesign.l)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            // As tall as the window leaves under the tiles, never shorter
            // than a usable list.
            .containerRelativeFrame(.vertical) { length, _ in
                max(LitheDesign.modeHeight, length - LitheDesign.upkeepHeadHeight)
            }
            .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous))
        }
        .onChange(of: disk.isScanning) { _, scanning in if scanning { UpkeepSummaryCard.noteScan() } }
        .onChange(of: cleanup.isScanning) { _, scanning in if scanning { UpkeepSummaryCard.noteScan() } }
    }

    private func tile(_ tile: Mode) -> some View {
        let selected = tile == mode
        return Button {
            withAnimation(reduceMotion ? nil : LitheDesign.spring) { mode = tile }
        } label: {
            HStack(spacing: LitheDesign.m) {
                Image(systemName: tile.symbol)
                    .font(LitheDesign.bubbleSymbolFont)
                    .foregroundStyle(selected ? Color.white : Color.accentColor)
                    .frame(width: LitheDesign.roundButtonSize + LitheDesign.s, height: LitheDesign.roundButtonSize + LitheDesign.s)
                    .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(LitheDesign.wash), in: Circle())
                VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                    Text(tile.title)
                        .font(LitheDesign.headingFont)
                        .foregroundStyle(.primary)
                    Text(detail(for: tile))
                        .font(LitheDesign.smallFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(LitheDesign.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.7), lineWidth: LitheDesign.hairline * 3)
                        .matchedGeometryEffect(id: "tile", in: lens)
                }
            }
            .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous), interactive: true)
            .contentShape(RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tile.title)
        .accessibilityValue(detail(for: tile))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// One line on each tile saying where that tool stands.
    private func detail(for tile: Mode) -> String {
        switch tile {
        case .disk:
            if disk.isScanning { return L10n.t("upkeep.disk.scanning") }
            return disk.root.map { Upkeep.bytes($0.size) } ?? L10n.t("upkeep.summary.notScanned")
        case .clean:
            if cleanup.isScanning { return L10n.t("upkeep.clean.scanning") }
            guard !cleanup.items.isEmpty else { return L10n.t("upkeep.summary.notScanned") }
            return Upkeep.bytes(cleanup.items.reduce(UInt64(0)) { $0 &+ $1.size })
        case .uninstall:
            return uninstall.apps.isEmpty ? L10n.t("upkeep.uninstall.search") : L10n.t("upkeep.tile.apps", uninstall.apps.count)
        case .repair:
            return L10n.t("upkeep.tile.repairs", optimize.tasks.count)
        }
    }
}

/// The page's head: how full the home volume is, as a big number and a bar,
/// and what the last cleaning scan found.
private struct UpkeepSummaryCard: View {

    @ObservedObject private var cleanup = Upkeep.cleanup
    @State private var usage = VolumeUsage.read()

    private static let lastScanKey = "upkeepLastScan"

    static func noteScan() {
        UserDefaults.standard.set(Date(), forKey: lastScanKey)
    }

    var body: some View {
        LitheCard {
            HStack(alignment: .top, spacing: LitheDesign.xl) {
                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Label(L10n.t("monitor.disk"), systemImage: "internaldrive")
                        .font(LitheDesign.headingFont)
                        .labelStyle(LitheMarkLabelStyle())
                    Text(L10n.t("upkeep.summary.used", Int((usage.usedFraction * 100).rounded())))
                        .font(LitheDesign.bigFont.monospacedDigit())
                        .foregroundStyle(usage.usedFraction > 0.9 ? LitheTone.warn.color : Color.primary)
                    ProportionBar(fraction: usage.usedFraction, tone: usage.usedFraction > 0.9 ? .warn : .accent)
                    Text(L10n.t("upkeep.summary.free", Upkeep.bytes(usage.free), Upkeep.bytes(usage.total)))
                        .font(LitheDesign.smallFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Text(L10n.t("upkeep.summary.cleanable"))
                        .font(LitheDesign.headingFont)
                    Text(cleanable)
                        .font(LitheDesign.bigFont.monospacedDigit())
                    Text(lastScan)
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(minWidth: LitheDesign.cardColumnMin / 2, alignment: .leading)
            }
            .padding(.vertical, LitheDesign.m)
        }
        .onAppear { usage = VolumeUsage.read() }
        .onChange(of: cleanup.isScanning) { usage = VolumeUsage.read() }
    }

    private var cleanable: String {
        guard !cleanup.items.isEmpty else { return "—" }
        return Upkeep.bytes(cleanup.items.reduce(UInt64(0)) { $0 &+ $1.size })
    }

    private var lastScan: String {
        guard let date = UserDefaults.standard.object(forKey: Self.lastScanKey) as? Date else {
            return L10n.t("upkeep.summary.notScanned")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        // "now", not "in 0 seconds" when the scan has only just started.
        formatter.dateTimeStyle = .named
        formatter.locale = L10n.language == .system ? Locale.current : Locale(identifier: L10n.language.rawValue)
        let now = Date()
        return L10n.t("upkeep.summary.lastScan", formatter.localizedString(for: min(date, now), relativeTo: now))
    }
}

/// The home volume's size and free space, read straight from the file system.
private struct VolumeUsage {
    var total: UInt64 = 0
    var free: UInt64 = 0

    var usedFraction: Double {
        total > 0 ? Double(total - min(free, total)) / Double(total) : 0
    }

    static func read() -> VolumeUsage {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ])
        return VolumeUsage(
            total: UInt64(values?.volumeTotalCapacity ?? 0),
            free: UInt64(max(values?.volumeAvailableCapacityForImportantUsage ?? 0, 0))
        )
    }
}

/// A thin bar for "this much of the whole".
struct ProportionBar: View {
    let fraction: Double
    var tone: LitheTone = .accent

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(LitheDesign.wash)
                Capsule()
                    .fill(tone.color)
                    .frame(width: max(geometry.size.width * min(max(fraction, 0), 1), LitheDesign.trackHeight))
            }
        }
        .frame(height: LitheDesign.trackHeight)
        .accessibilityHidden(true)
    }
}

/// A label whose icon takes the accent, the way a card heading's mark does.
struct LitheMarkLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: LitheDesign.s) {
            configuration.icon
                .font(LitheDesign.symbolFont)
                .foregroundStyle(Color.accentColor)
                .frame(width: LitheDesign.iconColumn)
            configuration.title
        }
    }
}
