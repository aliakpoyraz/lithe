import AppKit
import Foundation
import LitheUI
import Observation

/// Puts the displays back where they were when macOS mixes them up after waking
/// or docking.
///
/// It remembers how each set of displays was last left. After a wake or a dock
/// it waits for them to settle, looks once, and moves back what changed. What is
/// changed at any other time was meant and is remembered instead
/// (`ArrangementWatch`).
@MainActor
@Observable
final class ArrangementService {

    static let shared = ArrangementService()

    private static let enabledKey = "arrangement.guard"
    /// Not under the prefix that travels: these are this desk's displays.
    private static let memoryKey = "rememberedArrangements"

    private(set) var isEnabled: Bool

    @ObservationIgnored private var watch = ArrangementWatch()
    @ObservationIgnored private var memory: [String: Arrangement]
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        memory = defaults.data(forKey: Self.memoryKey)
            .flatMap { try? JSONDecoder().decode([String: Arrangement].self, from: $0) } ?? [:]
    }

    func activate() {
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ArrangementService.shared.woke() }
            }
        }
        if isEnabled { Task { await settled() } }
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        defaults.set(on, forKey: Self.enabledKey)
        guard on else { return }
        // As it stands now is how it should be.
        watch = ArrangementWatch()
        remember(Self.current())
    }

    // MARK: What happened

    private func woke() {
        guard isEnabled else { return }
        watch.disturbed(at: Date())
        // Not every wake announces a change; look anyway once the monitors have
        // had time to come back.
        DisplayCenter.shared.recheck(after: .seconds(5))
    }

    /// A display came or went.
    func disturbed() {
        guard isEnabled else { return }
        watch.disturbed(at: Date())
    }

    /// Lithe itself is about to change something because it was asked to.
    func trust() { watch.trust() }

    /// The displays have been still for a moment.
    func settled() async {
        let center = DisplayCenter.shared
        // A picture waiting for its "keep" is not an arrangement yet, and a
        // mirrored set has no places to speak of.
        guard isEnabled, !center.isApplying, center.pendingRevert == nil,
              !center.screens.contains(where: \.isMirrored) else { return }
        let now = Self.current()
        let remembered = memory[center.setKey.description]
        switch watch.settled(now, remembered: remembered, at: Date()) {
        case .nothing:
            break
        case .remember:
            remember(now)
        case .restore(let wrong):
            guard let remembered else { return }
            Log.display.info("\(wrong.count) display(s) moved while waking; putting them back")
            if await center.restore(remembered, wrong) {
                HUDService.shared.showMessage(L10n.t("arrangement.restored"), symbol: "rectangle.3.group")
            }
        }
    }

    private func remember(_ arrangement: Arrangement) {
        guard !arrangement.places.isEmpty else { return }
        memory[DisplayCenter.shared.setKey.description] = arrangement
        if let data = try? JSONEncoder().encode(memory) { defaults.set(data, forKey: Self.memoryKey) }
    }

    private static func current() -> Arrangement {
        let center = DisplayCenter.shared
        return Arrangement(places: Dictionary(
            center.screens.compactMap { screen in
                center.currentMode(for: screen).map { mode in
                    (screen.uuid, .init(
                        mode: mode.fingerprint.text,
                        x: Int(screen.origin.x), y: Int(screen.origin.y), rotation: screen.rotation
                    ))
                }
            },
            uniquingKeysWith: { first, _ in first }
        ))
    }
}
