import AppKit
import SwiftUI
import LitheUI

/// Shows somebody who has just updated what the edges of the trackpad can do
/// now, and lets them try it on the spot.
///
/// Sliding along an edge is not something anybody finds by looking, and a line
/// in a list of changes does not say what it feels like. So this opens by
/// itself, once; the Desktop page opens it again.
@MainActor
enum TrackpadTourWindow {

    private static var window: NSWindow?
    private static let lifecycle = Lifecycle()

    static var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    static func show() {
        NSApp.setActivationPolicy(.regular)
        let window = window ?? make()
        self.window = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        Launch.shared.trackpadTourShown()
    }

    static func close() {
        window?.close()
    }

    private static func make() -> NSWindow {
        let created = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: LitheDesign.welcomeWidth, height: LitheDesign.welcomeWidth),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.title = L10n.t("trackpad")
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.isOpaque = false
        created.backgroundColor = .clear
        created.isReleasedWhenClosed = false
        created.isMovableByWindowBackground = true
        created.delegate = lifecycle
        created.contentViewController = LitheGlassHostingController(
            rootView: TrackpadTourView(close: { TrackpadTourWindow.close() }),
            cornerRadius: LitheDesign.windowRadius
        )
        return created
    }

    private final class Lifecycle: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            // The animation goes with the window; the next one starts over.
            TrackpadTourWindow.window = nil
            if !LitheWindow.isOpen, !WelcomeWindow.isOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

struct TrackpadTourView: View {

    let close: () -> Void

    @State private var isTrying = false
    /// The edges slid along since the button was pressed.
    @State private var tried: Set<TrackpadEdge> = []

    private let service = TrackpadEdgeService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.l) {
            if isTrying { trying } else { showing }
        }
        .padding(LitheDesign.xl)
        .padding(.top, LitheDesign.l)
        .frame(width: LitheDesign.welcomeWidth)
        .animation(LitheDesign.motion, value: isTrying)
        .onChange(of: service.active) { _, edge in
            if isTrying, let edge { tried.insert(edge) }
        }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: LitheDesign.xs) {
            Text(title)
                .font(LitheDesign.bigFont)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(LitheDesign.bodyFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 1. What it does

    @ViewBuilder
    private var showing: some View {
        LitheTrackpadTour(
            tour: EdgeTour(edges: shown),
            map: map,
            symbols: map.symbols(of: shown),
            caption: caption,
            indicator: { map[$0.edge].example(at: $0.amount) }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(map.summary)

        heading(L10n.t("tour.title"), L10n.t(map.contains(.tabs) ? "tour.body.tabs" : "tour.body"))

        HStack(spacing: LitheDesign.s) {
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("tour.later"), action: close)
                .litheButtonStyle()
                .keyboardShortcut(.cancelAction)
            Button(L10n.t(service.isEnabled ? "tour.try" : "tour.enable")) {
                service.isEnabled = true
                isTrying = true
            }
            .litheButtonStyle(prominent: true)
            .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
    }

    /// What the edges do here; with all of them set to nothing, what they would
    /// do otherwise.
    private var map: EdgeMap { service.map.isActive ? service.map : .standard }

    /// The order they are shown in, without what this Mac cannot do.
    private var shown: [TrackpadEdge] {
        let jobs = service.jobs
        return [.top, .left, .right, .bottom].filter { map[$0] != .none && jobs.contains(map[$0]) }
    }

    private func caption(_ edge: TrackpadEdge) -> Text {
        Text(L10n.t("trackpad.edge.\(edge.rawValue)") + "  ").foregroundStyle(.secondary)
            + Text(L10n.t("trackpad.job.\(map[edge].rawValue)"))
    }

    // MARK: 2. Your turn

    @ViewBuilder
    private var trying: some View {
        VStack(spacing: LitheDesign.m) {
            LitheTourScene(frame: nil, active: service.active, map: map, symbols: marks)
            LitheTourCaption(service.active.map(caption))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(map.summary)

        heading(
            L10n.t("tour.try.title"),
            L10n.t(service.isListening ? "tour.try.body" : "trackpad.missing")
        )

        HStack(spacing: LitheDesign.s) {
            Button(L10n.t("tour.settings")) {
                close()
                LitheWindow.show(.desktop)
            }
            .litheButtonStyle()
            Spacer(minLength: LitheDesign.s)
            Button(L10n.t("tour.done"), action: close)
                .litheButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
    }

    /// An edge that has been tried is ticked off.
    private var marks: [TrackpadEdge: String] {
        map.symbols(of: shown).merging(
            tried.subtracting([service.active].compactMap { $0 }).map { ($0, "checkmark") }
        ) { _, tick in tick }
    }
}

// MARK: - What the edges are called and look like

extension EdgeMap {

    func symbols(of edges: [TrackpadEdge] = TrackpadEdge.allCases) -> [TrackpadEdge: String] {
        Dictionary(uniqueKeysWithValues: edges.compactMap { edge in self[edge].symbol.map { (edge, $0) } })
    }

    /// The picture in words, for VoiceOver.
    var summary: String {
        TrackpadEdge.allCases
            .map { L10n.t("trackpad.edge.\($0.rawValue)") + ": " + L10n.t("trackpad.job.\(self[$0].rawValue)") }
            .joined(separator: ", ")
    }
}

extension EdgeJob {

    var symbol: String? {
        switch self {
        case .none: nil
        case .brightness: "sun.max.fill"
        case .volume: "speaker.wave.2.fill"
        case .keyboardLight: "light.max"
        case .seek: "forward.fill"
        case .track: "forward.end.fill"
        case .tabs: "square.on.square"
        }
    }

    /// What the indicator says while this is shown, worded as the real one.
    /// Nothing for tabs, where it says nothing either.
    /// - Parameter amount: how far the finger has slid, 0 to 1.
    func example(at amount: Double) -> LitheHUDContent? {
        /// In steps of five, like the ticks.
        func level(from low: Double, to high: Double) -> LitheHUDContent {
            let value = ((low + (high - low) * amount) / 5).rounded() * 5
            return LitheHUDContent(
                symbol: symbol ?? "", title: L10n.t("trackpad.job.\(rawValue)"),
                value: "\(Int(value))", level: .init(value, in: 0...100)
            )
        }
        switch self {
        case .none, .tabs: return nil
        case .brightness: return level(from: 50, to: 100)
        case .volume: return level(from: 20, to: 80)
        case .keyboardLight: return level(from: 0, to: 100)
        case .seek:
            let skipped = Int((amount * Double(EdgeTour.ticks)).rounded()) * MediaControl.secondsPerSkip
            let second = 105 + Double(skipped)
            return LitheHUDContent(
                symbol: "forward.fill", title: L10n.t("hud.seek.seconds", "+\(skipped)"),
                value: PlaybackPosition.clock(second), level: .init(second, in: 0...200)
            )
        case .track:
            return LitheHUDContent(symbol: "forward.end.fill", title: L10n.t("hud.track.next"))
        }
    }
}
