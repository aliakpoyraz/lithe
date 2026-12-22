import SwiftUI
import LitheUI

/// How each panel item is named and drawn, wherever it is listed: the panel,
/// its editor, and the window's Menu Bar page.
extension PanelItem {

    /// The short label under a bubble.
    var label: String {
        switch self {
        case .brightness: return L10n.t("panelItem.brightness.name")
        case .volume: return L10n.t("panelItem.volume.name")
        case .scenes: return L10n.t("panelItem.scenes.name")
        case .micMute: return L10n.t("quick.mic")
        case .keepAwake: return L10n.t("quick.awake")
        case .presentation: return L10n.t("quick.presentation")
        case .smoothScroll: return L10n.t("quick.scroll")
        case .dockLock: return L10n.t("quick.dock")
        case .dpi: return L10n.t("quick.dpi")
        case .keepMic: return L10n.t("quick.keepMic")
        case .headphones: return L10n.t("quick.headphones")
        case .builtInDisplayOff: return L10n.t("quick.displayOff")
        case .xdrBoost: return L10n.t("quick.xdr")
        case .display: return L10n.t("tab.display")
        case .profiles: return L10n.t("profiles")
        case .monitor: return L10n.t("monitor")
        }
    }

    /// The full name, where there is room for it.
    var name: String { L10n.t("panelItem.\(rawValue).name") }

    /// One line saying what it does.
    var detail: String { L10n.t("panelItem.\(rawValue).detail") }

    var symbol: String {
        switch self {
        case .brightness: return "sun.max.fill"
        case .volume: return "speaker.wave.2.fill"
        case .scenes: return "square.on.square"
        case .micMute: return "mic.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .presentation: return "rectangle.on.rectangle"
        case .smoothScroll: return "computermouse"
        case .dockLock: return "dock.rectangle"
        case .dpi: return "lock.shield"
        case .keepMic: return "mic.badge.plus"
        case .headphones: return "headphones"
        case .builtInDisplayOff: return "laptopcomputer.slash"
        case .xdrBoost: return "sun.max.circle.fill"
        case .display: return "display"
        case .profiles: return "rectangle.stack"
        case .monitor: return "gauge.with.dots.needle.33percent"
        }
    }
}

// MARK: - Editing marks

/// The red minus or green plus on the upper left of an item being edited.
struct PanelEditMark: View {

    enum Kind {
        case remove, add
    }

    let kind: Kind
    let item: PanelItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: kind == .remove ? "minus" : "plus")
                .font(LitheDesign.markFont)
                .foregroundStyle(.white)
                .frame(width: LitheDesign.markSize, height: LitheDesign.markSize)
                .background(kind == .remove ? LitheTone.bad.color : LitheTone.ok.color, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(L10n.t(kind == .remove ? "panel.edit.hide" : "panel.edit.show", item.name))
        .accessibilityLabel(L10n.t(kind == .remove ? "panel.edit.hide" : "panel.edit.show", item.name))
    }
}

// MARK: - Reordering by hand

/// Reordering the way Control Center's editor does it, with no system drag
/// and drop (whose drag session showed a "not allowed" badge over most of
/// the panel): the held item lifts off and follows the pointer on a layer of
/// its own, a gap stays where it will land, and the others spring aside.
///
/// It is built not to shake. The places items can occupy are measured once,
/// when the drag starts, and held still for the whole drag, so a swap never
/// moves the ground the next decision is made on. The pointer has to be well
/// inside a place — not on its border — before the order changes, so resting
/// on an edge does not flip it back and forth. Only the other items animate;
/// the held one is drawn at the pointer with no animation. Nothing moves
/// between the panel and Available until the item is let go, so the panel
/// keeps its height while it is held.
@MainActor
@Observable
final class PanelReorder {

    static let space = "panelReorder"

    /// Live frames of every reorderable item, in the `space` coordinates.
    var frames: [PanelItem: CGRect] = [:]
    var availableZones: [PanelItem.Kind: CGRect] = [:]

    private(set) var dragging: PanelItem?
    private(set) var pointer: CGPoint = .zero
    private(set) var size: CGSize = .zero
    /// Where in the item it was picked up, so it does not jump to centre.
    private var grab: CGSize = .zero
    /// The places shown items of the held item's kind occupy, measured when
    /// the drag began.
    private var slots: [CGRect] = []
    /// The shown items of that kind, in the order the drag has made so far.
    private var sequence: [PanelItem] = []
    private var fromAvailable = false

    /// Centre of the floating copy.
    var floatingCenter: CGPoint {
        CGPoint(x: pointer.x - grab.width, y: pointer.y - grab.height)
    }

    func drag(_ item: PanelItem, to point: CGPoint, from start: CGPoint, store: PanelLayoutStore) {
        if dragging == nil { begin(item, from: start, store: store) }
        guard dragging == item else { return }
        pointer = point

        // From Available into the panel happens on release, so the panel
        // does not change height under the pointer.
        guard !fromAvailable,
              let slot = slot(at: point),
              let current = sequence.firstIndex(of: item),
              slot != current
        else { return }
        var next = sequence
        next.remove(at: current)
        next.insert(item, at: slot)
        sequence = next
        withAnimation(LitheDesign.spring) { store.update { $0.arrange(item.kind, as: next) } }
    }

    func end(store: PanelLayoutStore) {
        guard let item = dragging else { return }
        let kind = item.kind
        if fromAvailable {
            if let slot = slot(at: pointer) ?? (isOverShown(pointer) ? slots.count : nil) {
                withAnimation(LitheDesign.spring) {
                    store.update { layout in
                        var next = layout.visible(kind)
                        layout.show(item)
                        next.insert(item, at: min(slot, next.count))
                        layout.arrange(kind, as: next)
                    }
                }
            }
        } else if availableZones[kind]?.contains(pointer) == true {
            withAnimation(LitheDesign.spring) { store.update { $0.hide(item) } }
        }
        withAnimation(LitheDesign.spring) { dragging = nil }
        slots = []
        sequence = []
    }

    private func begin(_ item: PanelItem, from start: CGPoint, store: PanelLayoutStore) {
        let layout = store.layout
        let frame = frames[item] ?? CGRect(origin: start, size: .zero)
        dragging = item
        size = frame.size
        grab = CGSize(width: start.x - frame.midX, height: start.y - frame.midY)
        pointer = start
        fromAvailable = !layout.isVisible(item)
        sequence = layout.visible(item.kind)
        let measured = sequence.compactMap { frames[$0] }
        slots = measured.count == sequence.count ? measured : []
    }

    /// The place the pointer is well inside of, if any.
    private func slot(at point: CGPoint) -> Int? {
        slots.firstIndex { slot in
            // A wide row is only entered from above or below, and is held by
            // a handle at its very edge: no margin across it.
            let isRow = slot.width > slot.height * 3
            return slot.insetBy(
                dx: isRow ? 0 : min(slot.width * 0.18, LitheDesign.m),
                dy: min(slot.height * 0.18, LitheDesign.s)
            ).contains(point)
        }
    }

    /// Over the shown items at all, gaps included.
    private func isOverShown(_ point: CGPoint) -> Bool {
        guard let first = slots.first else { return false }
        return slots.dropFirst().reduce(first) { $0.union($1) }.contains(point)
    }
}

struct PanelFramesKey: PreferenceKey {
    static let defaultValue: [PanelItem: CGRect] = [:]
    static func reduce(value: inout [PanelItem: CGRect], nextValue: () -> [PanelItem: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct PanelAvailableZoneKey: PreferenceKey {
    static let defaultValue: [PanelItem.Kind: CGRect] = [:]
    static func reduce(value: inout [PanelItem.Kind: CGRect], nextValue: () -> [PanelItem.Kind: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {

    /// Makes an item one that can be picked up and carried to a new place.
    /// While it is held it leaves a gap here; the container draws the copy
    /// that follows the pointer (`panelReorderSpace`).
    func panelReorderable(_ item: PanelItem, reorder: PanelReorder, store: PanelLayoutStore) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: PanelFramesKey.self,
                    value: [item: geometry.frame(in: .named(PanelReorder.space))]
                )
            }
        }
        .opacity(reorder.dragging == item ? 0 : 1)
        // Where it will land: a soft, neutral outline the size of the item.
        // Never red; red in Lithe means an error or a muted microphone.
        .overlay {
            if reorder.dragging == item {
                RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [LitheDesign.xs, LitheDesign.xs - 1]))
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous))
            }
        }
        .gesture(
            DragGesture(minimumDistance: LitheDesign.xs, coordinateSpace: .named(PanelReorder.space))
                .onChanged { value in
                    reorder.drag(item, to: value.location, from: value.startLocation, store: store)
                }
                .onEnded { _ in reorder.end(store: store) }
        )
    }

    /// The area a shown item of these kinds is let go over to hide it.
    func panelAvailableZone(for kinds: [PanelItem.Kind] = PanelItem.Kind.allCases) -> some View {
        background {
            GeometryReader { geometry in
                let frame = geometry.frame(in: .named(PanelReorder.space))
                Color.clear.preference(
                    key: PanelAvailableZoneKey.self,
                    value: Dictionary(uniqueKeysWithValues: kinds.map { ($0, frame) })
                )
            }
        }
    }

    /// The container every reorderable item reports its place in, and the
    /// layer the held item floats on, drawn by `copy`.
    func panelReorderSpace<Copy: View>(
        _ reorder: PanelReorder,
        @ViewBuilder copy: @escaping (PanelItem) -> Copy
    ) -> some View {
        coordinateSpace(name: PanelReorder.space)
            .overlay(alignment: .topLeading) {
                if let item = reorder.dragging {
                    copy(item)
                        .frame(width: reorder.size.width, height: reorder.size.height)
                        .scaleEffect(1.06)
                        .shadow(color: .black.opacity(0.3), radius: LitheDesign.m, y: LitheDesign.xs)
                        .position(reorder.floatingCenter)
                        .allowsHitTesting(false)
                        .transaction { $0.animation = nil }
                }
            }
            .onPreferenceChange(PanelFramesKey.self) { frames in
                MainActor.assumeIsolated { reorder.frames = frames }
            }
            .onPreferenceChange(PanelAvailableZoneKey.self) { zones in
                MainActor.assumeIsolated { reorder.availableZones = zones }
            }
    }
}
