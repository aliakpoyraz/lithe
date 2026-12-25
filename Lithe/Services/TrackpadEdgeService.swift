import AppKit
import IOKit
import LitheUI
import Observation

/// The edges of the trackpad as sliders: brightness, volume, the keyboard's
/// light, or what is playing.
///
/// `EdgeSlide` decides what counts as a slide, `TrackpadReader` feeds it, and
/// this does what the edge is for. While a slide goes on the pointer is held
/// where it was.
///
/// Off until someone turns it on: it takes a strip of the trackpad that used to
/// be for pointing.
@MainActor
@Observable
final class TrackpadEdgeService {

    static let shared = TrackpadEdgeService()

    // All under a prefix that travels with exported settings.
    private static let enabledKey = "trackpad.edges"
    private static let mapKey = "trackpad.edgeJobs"
    private static let modifierKey = "trackpad.needsFn"
    private static let hapticsKey = "trackpad.haptics"

    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            listen()
            AccessibilityAccess.shared.wantsChanged()
        }
    }

    var map: EdgeMap {
        didSet {
            guard map != oldValue else { return }
            defaults.set(map.stored, forKey: Self.mapKey)
            if isListening { TrackpadReader.shared.setEdges(edges) } else { listen() }
            AccessibilityAccess.shared.wantsChanged()
        }
    }

    /// Only while fn is held, for whoever sets one off without meaning to.
    var needsFn: Bool {
        didSet { defaults.set(needsFn, forKey: Self.modifierKey) }
    }

    var hasHaptics: Bool {
        didSet { defaults.set(hasHaptics, forKey: Self.hapticsKey) }
    }

    private(set) var isListening = false
    /// The edge being slid along, for the picture in the settings.
    private(set) var active: TrackpadEdge?

    private enum Work {
        case brightness(ScreenInfo, EdgeLevel)
        case volume(EdgeLevel)
        case keyboardLight(EdgeLevel)
        case seek(EdgeCounter)
        case track(EdgeCounter)
        case tabs(NSRunningApplication, EdgeCounter)
    }

    /// Skipping in what is playing. Where it is takes a moment to find out, and
    /// the finger does not wait for it.
    private struct Seek {
        var skips = 0
        var isKnown = false
        var position: PlaybackPosition?
    }

    @ObservationIgnored private var work: Work?
    @ObservationIgnored private var seek = Seek()
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var heldAt: CGPoint?
    @ObservationIgnored private var guardTimer: Timer?
    @ObservationIgnored private var restart: Task<Void, Never>?
    @ObservationIgnored private var arrivals: IONotificationPortRef?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [Self.hapticsKey: true])
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        map = EdgeMap(stored: defaults.dictionary(forKey: Self.mapKey))
        needsFn = defaults.bool(forKey: Self.modifierKey)
        hasHaptics = defaults.bool(forKey: Self.hapticsKey)
        // Watched for only until it is there: nothing here breaks without it.
        AccessibilityAccess.shared.register("edgeTabs", .init(
            isWanted: { [weak self] in self?.needsAccess ?? false },
            changed: { _ in }
        ))
    }

    /// Tabs are the one job that needs a permission.
    var needsAccess: Bool {
        isEnabled && map.contains(.tabs) && !AccessibilityAccess.shared.isGranted
    }

    var isSupported: Bool { TrackpadReader.shared.isSupported }

    /// What can be chosen for an edge on this Mac.
    var jobs: [EdgeJob] {
        EdgeJob.allCases.filter { $0 != .keyboardLight || KeyboardLight.shared.isAvailable }
    }

    // MARK: Listening

    func activate() {
        TrackpadReader.shared.onSlide = { TrackpadEdgeService.shared.slid($0) }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { TrackpadEdgeService.shared.listenSoon() }
            }
        }
        watchForTrackpads()
        listen()
    }

    func shutdown() {
        restart?.cancel()
        TrackpadReader.shared.stop()
        finish()
    }

    private var edges: Set<TrackpadEdge> { Set(TrackpadEdge.allCases.filter { map[$0] != .none }) }

    private func listen() {
        if isEnabled, map.isActive {
            isListening = TrackpadReader.shared.start(edges: edges)
        } else {
            TrackpadReader.shared.stop()
            isListening = false
        }
    }

    /// After a wake, or when a trackpad connects: once it has settled.
    private func listenSoon() {
        guard isEnabled else { return }
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.listen()
        }
    }

    private func watchForTrackpads() {
        guard arrivals == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, .main)
        arrivals = port
        var iterator: io_iterator_t = 0
        let changed: IOServiceMatchingCallback = { _, iterator in
            // The notification is only armed again once the list is read out.
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            MainActor.assumeIsolated { TrackpadEdgeService.shared.listenSoon() }
        }
        guard IOServiceAddMatchingNotification(
            port, kIOFirstMatchNotification, IOServiceMatching("AppleMultitouchDevice"), changed, nil, &iterator
        ) == KERN_SUCCESS else { return }
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    // MARK: Sliding

    private func slid(_ output: EdgeSlide.Output) {
        switch output {
        case .began(let edge):
            finish()
            guard isMeant, let work = begin(map[edge]) else { return }
            self.work = work
            active = edge
            hold()
        case .moved(_, let distance):
            pin()
            move(distance)
        case .ended:
            finish()
        }
    }

    /// A palm while typing and a drag with the button down are not slides.
    private var isMeant: Bool {
        if needsFn, !CGEventSource.flagsState(.combinedSessionState).contains(.maskSecondaryFn) { return false }
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) > 0.5
            && !CGEventSource.buttonState(.combinedSessionState, button: .left)
    }

    private func begin(_ job: EdgeJob) -> Work? {
        switch job {
        case .none:
            return nil
        case .brightness:
            let brightness = BrightnessService.shared
            guard let screen = brightness.screenUnderPointer(), let level = brightness.level(for: screen) else { return nil }
            return .brightness(screen, EdgeLevel(level, in: brightness.range(for: screen)))
        case .volume:
            let audio = AudioService.shared
            audio.refresh()
            guard audio.canSetVolume else {
                HUDService.shared.showMessage(
                    L10n.t("hud.volume.fixed"), symbol: "speaker.slash.fill", detail: audio.currentOutput?.name
                )
                return nil
            }
            return .volume(EdgeLevel(audio.volume * 100))
        case .keyboardLight:
            return KeyboardLight.shared.level.map { .keyboardLight(EdgeLevel($0 * 100)) }
        case .seek:
            seek = Seek()
            lookup?.cancel()
            lookup = Task { [weak self] in
                let position = await MediaControl.position()
                guard let self, !Task.isCancelled else { return }
                self.seek.isKnown = true
                self.seek.position = position
                if self.seek.skips != 0 { self.skip(by: self.seek.skips) }
            }
            return .seek(.seek)
        case .track:
            return .track(.track)
        case .tabs:
            guard AccessibilityAccess.shared.refresh() else {
                HUDService.shared.showMessage(
                    L10n.t("trackpad.job.tabs"), symbol: "exclamationmark.triangle.fill",
                    detail: L10n.t("hud.needsAccess", AccessPane.current.name), tone: .warn
                )
                return nil
            }
            guard let browser = BrowserTabs.front else {
                HUDService.shared.showMessage(L10n.t("hud.tabs.none"), symbol: "square.on.square")
                return nil
            }
            return .tabs(browser, .tabs)
        }
    }

    private func move(_ distance: Double) {
        let hud = HUDService.shared
        switch work {
        case .brightness(let screen, var level):
            let before = level.value
            let tick = level.move(distance)
            work = .brightness(screen, level)
            guard level.value != before else { return }
            BrightnessService.shared.setLevel(level.value, for: screen)
            hud.showBrightness(of: screen, announces: false)
            feel(tick)
        case .volume(var level):
            let before = level.value
            let tick = level.move(distance)
            work = .volume(level)
            guard level.value != before else { return }
            AudioService.shared.setHeardVolume(level.value / 100)
            hud.showOutputVolume(announces: false)
            feel(tick)
        case .keyboardLight(var level):
            let before = level.value
            let tick = level.move(distance)
            work = .keyboardLight(level)
            guard level.value != before else { return }
            KeyboardLight.shared.level = level.value / 100
            hud.showKeyboardLight(level.value, announces: false)
            feel(tick)
        case .seek(var counter):
            let count = counter.move(distance)
            work = .seek(counter)
            guard count != 0 else { return }
            seek.skips += count
            if seek.isKnown { skip(by: count) }
            feel(.step)
        case .track(var counter):
            let count = counter.move(distance)
            work = .track(counter)
            guard count != 0 else { return }
            MediaControl.changeTrack(forward: count > 0)
            hud.showTrack(forward: count > 0)
            feel(.end)
        case .tabs(let browser, var counter):
            // Nothing on screen but the tabs themselves, which say it better.
            let count = counter.move(distance)
            work = .tabs(browser, counter)
            guard count != 0 else { return }
            BrowserTabs.move(count, in: browser)
            feel(.step)
        case nil:
            break
        }
    }

    /// - Parameter count: the skips not sent yet.
    private func skip(by count: Int) {
        let seconds = seek.skips * MediaControl.secondsPerSkip
        var place: (second: Double, of: Double)?
        if let position = seek.position {
            let second = position.target(skipping: Double(seconds), now: Date())
            MediaControl.go(to: second)
            place = (second, position.duration)
        } else {
            MediaControl.skip(count)
        }
        HUDService.shared.showSeek(seconds, forward: count > 0, to: place, announces: false)
    }

    private func finish() {
        release()
        switch work {
        // Said once, at the end, rather than at every step of the way.
        case .brightness, .volume, .keyboardLight, .seek: HUDService.shared.announceShown()
        case .track, .tabs, nil: break
        }
        work = nil
        active = nil
    }

    private func feel(_ tick: EdgeLevel.Tick?) {
        guard hasHaptics, let tick else { return }
        TrackpadReader.shared.tick(tick)
    }

    // MARK: The pointer

    /// The finger that slides drags the pointer along, so it is put back where it
    /// was, on every movement. macOS also ignores the mouse for a moment after
    /// each time, which keeps the pointer from trembling. Letting go of the mouse
    /// with `CGAssociateMouseAndMouseCursorPosition` would be the obvious way, but
    /// it does nothing for an app in the background.
    private func hold() {
        heldAt = CGEvent(source: nil)?.location
        pin()
        // A finger the driver loses track of must not leave the pointer stuck.
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                if TrackpadReader.shared.silence > 2 { TrackpadReader.shared.reset() }
                TrackpadEdgeService.shared.pin()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        guardTimer = timer
    }

    private func pin() {
        guard let heldAt else { return }
        CGWarpMouseCursorPosition(heldAt)
    }

    private func release() {
        guardTimer?.invalidate()
        guardTimer = nil
        guard let heldAt else { return }
        let drift = CGEvent(source: nil).map { hypot($0.location.x - heldAt.x, $0.location.y - heldAt.y) } ?? 0
        Log.display.info("edge slide over, pointer drifted \(Int(drift), privacy: .public) pt")
        pin()
        self.heldAt = nil
        // Ends the moment of ignoring the mouse that came with the last one.
        CGAssociateMouseAndMouseCursorPosition(1)
    }
}
