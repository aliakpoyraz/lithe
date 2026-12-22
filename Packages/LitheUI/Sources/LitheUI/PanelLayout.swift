import Foundation
import Observation

/// One thing the menu bar panel can show.
public enum PanelItem: String, CaseIterable, Codable, Sendable, Identifiable {

    // Sliders, and the row of scene chips that sits among them.
    case brightness, volume, scenes
    // Quick switches.
    case micMute, keepAwake, presentation, smoothScroll, dockLock, dpi
    case keepMic, headphones, builtInDisplayOff, xdrBoost
    // Subjects.
    case display, profiles, monitor

    public enum Kind: String, CaseIterable, Sendable {
        case slider, toggle, subject
    }

    public var id: String { rawValue }

    public var kind: Kind {
        switch self {
        case .brightness, .volume, .scenes: return .slider
        case .display, .profiles, .monitor: return .subject
        default: return .toggle
        }
    }
}

/// What the panel shows and in which order: every item has a place, and an
/// item that is hidden keeps it, waiting under Available until it is put back.
/// Nothing is ever lost by hiding it.
public struct PanelLayout: Equatable, Sendable {

    /// Every item exactly once. Only the order within one kind matters.
    public private(set) var order: [PanelItem]
    public private(set) var hidden: Set<PanelItem>

    /// The panel as it was before it could be edited: both sliders, the six
    /// switches it always had, and the three subjects.
    public static let standard = PanelLayout(
        order: PanelItem.allCases,
        hidden: [.keepMic, .headphones, .builtInDisplayOff, .xdrBoost]
    )

    /// Takes whatever it is given and makes it whole: duplicates dropped, and
    /// an item missing from `order` — one added in a later version — joins at
    /// the end, hidden, so an update never rearranges someone's panel.
    public init(order: [PanelItem], hidden: Set<PanelItem>) {
        var seen = Set<PanelItem>()
        var whole = order.filter { seen.insert($0).inserted }
        let missing = PanelItem.allCases.filter { !seen.contains($0) }
        whole.append(contentsOf: missing)
        self.order = whole
        self.hidden = hidden.union(missing)
    }

    // MARK: Reading

    public func visible(_ kind: PanelItem.Kind) -> [PanelItem] {
        order.filter { $0.kind == kind && !hidden.contains($0) }
    }

    public func available(_ kind: PanelItem.Kind) -> [PanelItem] {
        order.filter { $0.kind == kind && hidden.contains($0) }
    }

    public func isVisible(_ item: PanelItem) -> Bool {
        !hidden.contains(item)
    }

    public var isStandard: Bool { self == .standard }

    // MARK: Changing

    public mutating func hide(_ item: PanelItem) {
        hidden.insert(item)
    }

    /// Back in the panel, at the end of what its kind already shows.
    public mutating func show(_ item: PanelItem) {
        guard hidden.contains(item) else { return }
        hidden.remove(item)
        order.removeAll { $0 == item }
        let anchor = order.lastIndex { $0.kind == item.kind && !hidden.contains($0) }
            ?? order.lastIndex { $0.kind == item.kind }
        order.insert(item, at: anchor.map { $0 + 1 } ?? order.endIndex)
    }

    public mutating func setVisible(_ visible: Bool, _ item: PanelItem) {
        if visible { show(item) } else { hide(item) }
    }

    /// Puts `item` where `target` is, the way a dragged switch takes the place
    /// of the one it is dropped on: after it when moving forward, before it
    /// when moving back. Only within one kind.
    public mutating func move(_ item: PanelItem, to target: PanelItem) {
        guard item != target, item.kind == target.kind,
              let from = order.firstIndex(of: item),
              let to = order.firstIndex(of: target)
        else { return }
        order.remove(at: from)
        order.insert(item, at: to)
    }

    /// Lays the shown items of one kind out in exactly this order, in the
    /// places shown items of that kind already hold; hidden items keep theirs.
    /// What a drag ends in. Items not shown, or of another kind, are ignored.
    public mutating func arrange(_ kind: PanelItem.Kind, as sequence: [PanelItem]) {
        let current = visible(kind)
        let wanted = sequence.filter { $0.kind == kind && current.contains($0) }
        guard Set(wanted) == Set(current), wanted.count == current.count else { return }
        var next = wanted.makeIterator()
        order = order.map { item in
            item.kind == kind && !hidden.contains(item) ? (next.next() ?? item) : item
        }
    }

    /// One step earlier among the visible items of its kind; for the keyboard.
    public mutating func moveEarlier(_ item: PanelItem) {
        let shown = visible(item.kind)
        guard let index = shown.firstIndex(of: item), index > 0 else { return }
        move(item, to: shown[index - 1])
    }

    /// One step later among the visible items of its kind.
    public mutating func moveLater(_ item: PanelItem) {
        let shown = visible(item.kind)
        guard let index = shown.firstIndex(of: item), index < shown.count - 1 else { return }
        move(item, to: shown[index + 1])
    }

    public mutating func reset() {
        self = .standard
    }
}

// MARK: - Stored form

extension PanelLayout: Codable {

    private enum CodingKeys: String, CodingKey {
        case order, hidden
    }

    /// Read as plain names so a name this version does not know — written by
    /// a newer one — is skipped rather than failing the whole layout.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let order = try container.decode([String].self, forKey: .order).compactMap(PanelItem.init(rawValue:))
        let hidden = try container.decode([String].self, forKey: .hidden).compactMap(PanelItem.init(rawValue:))
        self.init(order: order, hidden: Set(hidden))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(order.map(\.rawValue), forKey: .order)
        try container.encode(order.filter { hidden.contains($0) }.map(\.rawValue), forKey: .hidden)
    }
}

/// The panel's layout, kept in the user's defaults. The panel and the
/// window's Menu Bar page both edit this one.
@MainActor
@Observable
public final class PanelLayoutStore {

    public static let shared = PanelLayoutStore()

    public private(set) var layout: PanelLayout

    private let defaults: UserDefaults
    private static let key = "panelLayout"

    /// No stored layout — a first launch, or an install from before the panel
    /// could be edited — is the standard one, which is what that panel showed.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode(PanelLayout.self, from: data) {
            layout = stored
        } else {
            layout = .standard
        }
    }

    public func update(_ change: (inout PanelLayout) -> Void) {
        var copy = layout
        change(&copy)
        guard copy != layout else { return }
        layout = copy
        if let data = try? JSONEncoder().encode(copy) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
