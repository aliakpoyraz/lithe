import AppKit
import CoreAudio
import Foundation
import LitheUI
import Observation

/// What a monitor's own menu holds besides its picture: the input it shows and
/// how loud its speakers are.
///
/// Only monitors that answer over DDC appear here. macOS offers neither: the
/// input is the monitor's business as far as it is concerned, and the volume of
/// speakers behind a DisplayPort or HDMI cable is greyed out in the menu bar.
@MainActor
@Observable
final class MonitorService {

    static let shared = MonitorService()

    struct State: Equatable {
        /// The code of the input in use, when the monitor says.
        var input: Int?
        /// 0…1, nil when the monitor has no volume to set.
        var volume: Double?
        /// Nil when the monitor has no mute of its own; its volume goes to zero
        /// instead.
        var isMuted: Bool?
        /// What to come back to from a mute made out of the volume.
        var volumeBeforeMute: Double?

        var isSilent: Bool { isMuted == true || volume == 0 }
    }

    private(set) var states: [String: State] = [:]
    /// Inputs somebody edited, by display UUID. A monitor without an entry has
    /// the standard list.
    private(set) var editedInputs: [String: [MonitorInput]]

    @ObservationIgnored private var volumeTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var inputTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private static let inputsKey = "monitor.inputs"

    private init() {
        editedInputs = defaults.data(forKey: Self.inputsKey)
            .flatMap { try? JSONDecoder().decode([String: [MonitorInput]].self, from: $0) } ?? [:]
    }

    // MARK: Following the displays

    /// Asks each monitor what it is set to. A monitor that stops answering keeps
    /// what it said last for as long as it is connected.
    func sync(_ screens: [ScreenInfo]) {
        let monitors = screens.filter(\.supportsDDC)
        let connected = Set(monitors.map(\.uuid))
        if states.keys.contains(where: { !connected.contains($0) }) {
            states = states.filter { connected.contains($0.key) }
        }
        probeTask?.cancel()
        guard DDCService.shared.isSupported, !monitors.isEmpty else { return }
        probeTask = Task {
            for screen in monitors {
                let id = screen.displayID
                let input = await DDCService.shared.readPatiently(.input, from: id)
                let volume = await DDCService.shared.read(.volume, from: id)
                let mute = await DDCService.shared.read(.mute, from: id)
                guard !Task.isCancelled else { return }
                // Said nothing at all: not a monitor to offer any of this on,
                // unless it has spoken before.
                guard input != nil || volume != nil || mute != nil else { continue }
                var state = states[screen.uuid] ?? State()
                if let input { state.input = Int(input.current & 0xFF) }
                if let volume, volume.max > 0, volumeTasks[screen.uuid] == nil {
                    state.volume = min(Double(volume.current) / Double(volume.max), 1)
                }
                // 1 and 2 are the only answers that mean anything here.
                if let mute, (1...2).contains(mute.current) { state.isMuted = mute.current == 1 }
                if states[screen.uuid] != state { states[screen.uuid] = state }
            }
        }
    }

    // MARK: Inputs

    /// The monitor answers about its input, so switching it means something.
    func canSwitchInput(_ screen: ScreenInfo) -> Bool { states[screen.uuid]?.input != nil }

    func inputs(for uuid: String) -> [MonitorInput] { editedInputs[uuid] ?? MonitorInput.standard }

    func currentInput(of screen: ScreenInfo) -> MonitorInput? {
        states[screen.uuid]?.input.flatMap { inputs(for: screen.uuid).matching(code: $0) }
    }

    /// The panel's row: what can be switched to from here.
    func offeredInputs(for screen: ScreenInfo) -> [MonitorInput] {
        inputs(for: screen.uuid).offered(current: states[screen.uuid]?.input)
    }

    func setInputs(_ list: [MonitorInput]?, for uuid: String) {
        editedInputs[uuid] = list == MonitorInput.standard ? nil : list
        if let data = try? JSONEncoder().encode(editedInputs) { defaults.set(data, forKey: Self.inputsKey) }
    }

    /// Says where it is going first and goes a moment later: once the monitor
    /// has switched, nothing Lithe draws can be seen on it.
    func switchInput(of screen: ScreenInfo, to input: MonitorInput) {
        let previous = currentInput(of: screen)
        guard previous?.id != input.id else { return }
        HUDService.shared.showInput(input, insteadOf: previous, on: screen)
        // One per monitor: a profile can send several on their way at once.
        inputTasks[screen.uuid]?.cancel()
        inputTasks[screen.uuid] = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let ok = await DDCService.shared.write(.input, value: UInt16(input.code), to: screen.displayID)
            guard ok else {
                HUDService.shared.showMessage(
                    L10n.t("monitor.input.failed", screen.name), symbol: "exclamationmark.triangle.fill", tone: .warn)
                return
            }
            states[screen.uuid]?.input = input.code
        }
    }

    /// The shortcut: the next shown input of the monitor under the pointer, or
    /// of the only one there is.
    func switchToNextInput() {
        let capable = DisplayCenter.shared.screens.filter(canSwitchInput)
        let pointer = NSEvent.mouseLocation
        // Pointer coordinates count from the bottom of the first screen.
        let height = NSScreen.screens.first?.frame.height ?? 0
        let point = CGPoint(x: pointer.x, y: height - pointer.y)
        guard let screen = capable.first(where: { $0.frame.contains(point) }) ?? capable.first else {
            HUDService.shared.showMessage(L10n.t("monitor.input.none"), symbol: "rectangle.2.swap", tone: .warn)
            return
        }
        guard let next = inputs(for: screen.uuid).next(after: states[screen.uuid]?.input) else {
            HUDService.shared.showMessage(
                L10n.t("monitor.input.onlyOne"), symbol: "rectangle.2.swap", detail: screen.name, tone: .warn)
            return
        }
        switchInput(of: screen, to: next)
    }

    // MARK: Sound

    /// The monitor whose speakers are playing, when only the monitor itself can
    /// set how loud. Everything that shows or changes the output volume asks
    /// this first.
    var speaker: String? {
        let audio = AudioService.shared
        guard let output = audio.currentOutput else { return nil }
        return MonitorKey.Routing.speaker(
            output: output.name,
            isDisplay: audio.outputIsDisplay,
            systemSetsVolume: audio.systemSetsVolume,
            monitors: DisplayCenter.shared.screens.compactMap { screen in
                states[screen.uuid]?.volume == nil ? nil : (screen.uuid, screen.name)
            },
            externals: DisplayCenter.shared.screens.count { !$0.isBuiltIn }
        )
    }

    func volume(of uuid: String) -> Double? {
        guard let state = states[uuid], let volume = state.volume else { return nil }
        return state.isMuted == true ? 0 : volume
    }

    func setVolume(_ value: Double, of uuid: String) {
        guard let displayID = ScreenInfo.displayID(forUUID: uuid), var state = states[uuid], state.volume != nil else { return }
        let level = min(max(value, 0), 1)
        state.volume = level
        state.volumeBeforeMute = nil
        // Turning it up is asking to hear something.
        if state.isMuted == true, level > 0 {
            state.isMuted = false
            Task { await DDCService.shared.write(.mute, value: 2, to: displayID) }
        }
        states[uuid] = state
        send(level, uuid, displayID)
    }

    /// From where it was before a mute, as the system's own keys do it.
    func stepVolume(_ delta: Double, of uuid: String) {
        guard let state = states[uuid], let volume = state.volume else { return }
        setVolume((state.volumeBeforeMute ?? volume) + delta, of: uuid)
    }

    func toggleMute(of uuid: String) {
        guard let displayID = ScreenInfo.displayID(forUUID: uuid), var state = states[uuid], let volume = state.volume else { return }
        if let muted = state.isMuted {
            state.isMuted = !muted
            states[uuid] = state
            Task { await DDCService.shared.write(.mute, value: muted ? 2 : 1, to: displayID) }
        } else if volume > 0 {
            state.volumeBeforeMute = volume
            state.volume = 0
            states[uuid] = state
            send(0, uuid, displayID)
        } else {
            let back = state.volumeBeforeMute ?? 0.25
            state.volumeBeforeMute = nil
            state.volume = back
            states[uuid] = state
            send(back, uuid, displayID)
        }
    }

    /// One write per quiet 80 ms, as with brightness: the bus is slow and a
    /// held key would flood it.
    private func send(_ level: Double, _ uuid: String, _ displayID: CGDirectDisplayID) {
        volumeTasks[uuid]?.cancel()
        volumeTasks[uuid] = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            await DDCService.shared.write(.volume, percent: Int((level * 100).rounded()), to: displayID)
            if !Task.isCancelled { volumeTasks[uuid] = nil }
        }
    }
}
