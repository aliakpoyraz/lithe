import AppKit
import Foundation
import LitheUI
import Observation

/// Moves the brightness through the day on the displays that follow the
/// schedule.
///
/// It writes only when the day itself moves on. In between, the display belongs
/// to whoever is sitting at it, and to macOS's own automatic brightness. A level
/// set by hand silences it until the next day's first change.
@MainActor
@Observable
final class ScheduleService {

    static let shared = ScheduleService()

    private static let scheduleKey = "schedule.day"
    /// Not under the prefix that travels: it is about today, here.
    private static let quietKey = "quietSchedule"

    var schedule: BrightnessSchedule {
        didSet {
            guard schedule != oldValue else { return }
            if let data = try? JSONEncoder().encode(schedule) { defaults.set(data, forKey: Self.scheduleKey) }
            // Someone at the settings wants to see what they set.
            applied = [:]
            tick()
        }
    }

    /// Until when each display is left alone, by UUID.
    private(set) var quiet: [String: Date]

    /// What the schedule last asked of each display.
    @ObservationIgnored private var applied: [String: Double] = [:]
    @ObservationIgnored private var timer: Timer?
    /// Just woken, a monitor is not listening yet; nothing is sent before this.
    @ObservationIgnored private var readyAt = Date.distantPast
    @ObservationIgnored private var hasWoken = false
    /// Writes in a row that did not reach a monitor.
    @ObservationIgnored private var misses: [String: Int] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        schedule = defaults.data(forKey: Self.scheduleKey)
            .flatMap { try? JSONDecoder().decode(BrightnessSchedule.self, from: $0) } ?? BrightnessSchedule()
        quiet = defaults.dictionary(forKey: Self.quietKey) as? [String: Date] ?? [:]
    }

    func activate() {
        let brightness = BrightnessService.shared
        brightness.onTouched = { ScheduleService.shared.touched($0) }
        // The first level can only be set once the display has told its own.
        brightness.onProbed = { ScheduleService.shared.tick() }
        brightness.onWritten = { ScheduleService.shared.written($0, $1) }
        let again: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated { ScheduleService.shared.tick() }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ScheduleService.shared.woke() }
            }
        }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: again)
        }
        tick()
    }

    // MARK: Following

    func follows(_ screen: ScreenInfo) -> Bool { schedule.displays.contains(screen.uuid) }

    func setFollows(_ on: Bool, _ screen: ScreenInfo) {
        setQuiet(nil, for: screen.uuid)
        if on { schedule.displays.insert(screen.uuid) } else { schedule.displays.remove(screen.uuid) }
    }

    /// When it takes over again, if it has been overruled.
    func quietUntil(_ screen: ScreenInfo) -> Date? {
        quiet[screen.uuid].flatMap { $0 > Date() ? $0 : nil }
    }

    func resume(_ screen: ScreenInfo) {
        setQuiet(nil, for: screen.uuid)
        applied[screen.uuid] = nil
        tick()
    }

    /// Whether it is at work on any display right now; for the panel's status line.
    var isRunning: Bool {
        DisplayCenter.shared.screens.contains { follows($0) && quietUntil($0) == nil }
    }

    private func touched(_ uuid: String) {
        let now = Date()
        guard schedule.displays.contains(uuid), quiet[uuid].map({ $0 <= now }) ?? true else { return }
        setQuiet(schedule.resumes(after: now), for: uuid)
    }

    private func setQuiet(_ until: Date?, for uuid: String) {
        guard quiet[uuid] != until else { return }
        quiet[uuid] = until
        defaults.set(quiet, forKey: Self.quietKey)
    }

    private func woke() {
        readyAt = Date().addingTimeInterval(5)
        hasWoken = true
        tick()
    }

    /// A level that did not get there is sent again, a few times: the monitor
    /// may have been asleep or switching inputs.
    private func written(_ uuid: String, _ ok: Bool) {
        guard applied[uuid] != nil else { return }
        guard !ok else {
            misses[uuid] = nil
            return
        }
        applied[uuid] = nil
        misses[uuid, default: 0] += 1
        if misses[uuid, default: 0] <= 5 { look(in: min(timer?.fireDate.timeIntervalSinceNow ?? 30, 30)) }
    }

    // MARK: The day

    private func look(in seconds: TimeInterval) {
        timer?.invalidate()
        let next = Timer(timeInterval: max(seconds, 0.1), repeats: false) { _ in
            MainActor.assumeIsolated { ScheduleService.shared.tick() }
        }
        next.tolerance = next.timeInterval / 5
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func tick() {
        timer?.invalidate()
        timer = nil
        guard !schedule.displays.isEmpty else { return }
        let now = Date()
        guard now >= readyAt else { return look(in: readyAt.timeIntervalSince(now)) }
        let brightness = BrightnessService.shared

        for screen in DisplayCenter.shared.screens {
            guard let last = applied[screen.uuid] else { continue }
            if brightness.wasMoved(screen, from: last) {
                applied[screen.uuid] = nil
                touched(screen.uuid)
            } else if hasWoken, brightness.backend(for: screen) == .ddc {
                // What was sent while it slept may never have arrived.
                applied[screen.uuid] = nil
            }
        }
        hasWoken = false

        if let level = schedule.level(at: now) {
            for screen in DisplayCenter.shared.screens where follows(screen) && !screen.isMirrored {
                if let until = quiet[screen.uuid] {
                    guard until <= now else { continue }
                    setQuiet(nil, for: screen.uuid)
                }
                guard brightness.level(for: screen) != nil else { continue }
                if let last = applied[screen.uuid], abs(last - level) < 0.5 { continue }
                applied[screen.uuid] = level
                brightness.setLevel(level, for: screen, by: .schedule)
            }
        }
        // A display that went away is told again when it comes back.
        let present = Set(DisplayCenter.shared.screens.map(\.uuid))
        applied = applied.filter { present.contains($0.key) }

        look(in: schedule.pause(at: now))
    }
}
