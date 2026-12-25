import AppKit
import CoreGraphics
import Foundation
import LitheUI
import NetworkKit

/// The current display state as text: in full for `--dump`, and shortened for a
/// bug report.
///
/// Deliberately prints the IOKit flags: when a monitor "looks wrong" after a
/// reconfiguration the cause is almost always an active mode that is not the
/// panel's native timing, and that is invisible in System Settings.
enum Diagnostics {

    // MARK: For a bug report

    static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let build = sysctl("kern.osversion").map { " (\($0))" } ?? ""
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)\(build)"
    }

    /// `Mac16,1`: which Mac, not whose.
    static var model: String { sysctl("hw.model") ?? "?" }

    /// A television or another Mac over AirPlay is named after its owner.
    private static func publicName(of screen: ScreenInfo) -> String {
        screen.isBuiltIn || DisplayRecord.isNamedByMaker(screen.displayID) ? screen.name : "external display"
    }

    /// What helps with a problem and nothing that says who has it: no user
    /// name, no path, no network name, no serial number, and only the start of
    /// a display's identifier. In English whatever the interface is in: it is
    /// read on GitHub.
    @MainActor
    static func report() async -> String {
        let screens = ScreenInfo.online()
        let setKey = DisplaySetKey(screens)
        var lines = [
            "Lithe \(AppVersion.short) (\(AppVersion.build)), macOS \(systemVersion), \(model)",
            "permission   \(AccessibilityAccess.shared.grant)",
            "installed    \(Bundle.main.bundlePath.hasPrefix("/Applications/") ? "Applications" : "elsewhere")",
            "language     \(L10n.language.rawValue)",
            "DPI          \(Bypass.mode.rawValue), \(Bypass.isActive ? "running" : "idle")",
            "scroll       \(ScrollService.isEnabledSetting ? "on" : "off")",
            "dock         \(DockLockService.shared.mode.rawValue)",
            "look         \(look)",
            "shortcuts    \(shortcutProblems)",
            "monitor keys \(monitorKeys)",
            "trackpad     \(trackpad)",
            "schedule     \(schedule)",
            "arrangement  \(ArrangementService.shared.isEnabled ? "kept" : "off")",
            "lid closed   \(screens.contains(where: \.isBuiltIn) ? "no" : "yes")",
        ]
        for screen in screens {
            lines.append("")
            lines.append("\(publicName(of: screen))\(screen.isMain ? ", main" : "")\(screen.isBuiltIn ? ", built-in" : "")\(screen.isMirrored ? ", mirrored" : "")")
            lines.append("  id          \(screen.uuid.prefix(8)), 0x\(String(screen.vendorID, radix: 16))/0x\(String(screen.modelID, radix: 16))")
            if let current = ModeService.current(for: screen.displayID) {
                lines.append("  active mode \(describe(current))")
            }
            if let native = ModeService.nativeMode(for: screen.displayID) {
                lines.append("  native mode \(describe(native))")
            }
            lines.append("  modes       \(ModeService.modes(for: screen.displayID).count)")
            let brightness = BrightnessService.shared
            let silent = brightness.unanswered.contains(screen.uuid) ? ", not answering" : ""
            lines.append("  brightness  \(brightness.backend(for: screen)?.rawValue ?? "unknown")\(silent)")
            if screen.rotation != 0 { lines.append("  rotation    \(screen.rotation)") }
            if screen.supportsDDC {
                lines.append("  DDC         \(await ddcSummary(screen.displayID))")
            }
            if let link = LinkInfo.link(for: screen.uuid, in: setKey) {
                lines.append("  link        \(link.label)")
            }
            if let bits = LinkInfo.framebufferBitsPerChannel(for: screen.displayID) {
                lines.append("  framebuffer \(bits)-bit per channel")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// What the edges of the trackpad are set to do.
    @MainActor
    private static var trackpad: String {
        let edges = TrackpadEdgeService.shared
        guard edges.isSupported else { return "unavailable" }
        guard edges.isEnabled else { return "off" }
        let jobs = TrackpadEdge.allCases.map { "\($0.rawValue) \(edges.map[$0].rawValue)" }.joined(separator: ", ")
        return (edges.isListening ? "" : "no trackpad, ") + jobs
    }

    /// The accessibility switches that change how Lithe draws.
    @MainActor
    private static var look: String {
        let workspace = NSWorkspace.shared
        var parts = [LitheGlass.isLiquid ? "glass" : "material"]
        if workspace.accessibilityDisplayShouldReduceTransparency { parts.append("reduce transparency") }
        if workspace.accessibilityDisplayShouldIncreaseContrast { parts.append("increase contrast") }
        if workspace.accessibilityDisplayShouldReduceMotion { parts.append("reduce motion") }
        return parts.joined(separator: ", ")
    }

    @MainActor
    private static var monitorKeys: String {
        let keys = MonitorKeyService.shared
        return keys.isEnabled ? (keys.isRunning ? "on" : "on, not running") : "off"
    }

    /// The rules without the city: where somebody lives is not needed to see
    /// what the schedule does.
    @MainActor
    private static var schedule: String {
        let service = ScheduleService.shared
        guard !service.schedule.displays.isEmpty else { return "off" }
        let rules = service.schedule.rules.filter(\.isOn).count
        return "\(service.schedule.displays.count) displays, \(rules) rules, \(service.isRunning ? "running" : "quiet")"
    }

    @MainActor
    private static var shortcutProblems: String {
        let problems = HotkeyService.shared.problems
        guard !problems.isEmpty else { return "ok" }
        return problems.keys
            .sorted { $0.rawValue < $1.rawValue }
            .map { "\($0) \(problems[$0] == .taken ? "taken" : "duplicate")" }
            .joined(separator: ", ")
    }

    private static func ddcSummary(_ displayID: CGDirectDisplayID) async -> String {
        guard DDCService.shared.isSupported else { return "not on this Mac" }
        let features: [(String, DDCService.VCP)] = [
            ("brightness", .brightness), ("contrast", .contrast),
            ("volume", .volume), ("mute", .mute), ("input", .input),
        ]
        var parts: [String] = []
        for (name, feature) in features {
            if let reading = await DDCService.shared.read(feature, from: displayID) {
                parts.append("\(name) \(reading.current)/\(reading.max)")
            }
        }
        return parts.isEmpty ? "no response" : parts.joined(separator: ", ")
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }

    // MARK: In full

    static func dump() {
        let screens = ScreenInfo.online()
        // DDC is the part most likely to be silently broken on a given machine,
        // so the dump probes it rather than only describing what should happen.
        let ddc = probeDDC(screens)

        print("Lithe — display dump")
        print("Layout key: \(DisplaySetKey(screens))")
        print("Lid closed: \(screens.contains(where: \.isBuiltIn) ? "no" : "yes")")
        print("")

        for screen in screens {
            print("\(screen.name)")
            print("  displayID   \(screen.displayID)")
            print("  uuid        \(screen.uuid)")
            print("  built-in    \(screen.isBuiltIn ? "yes" : "no")")
            print("  main        \(screen.isMain ? "yes" : "no")")
            print("  vendor/model 0x\(String(screen.vendorID, radix: 16))/0x\(String(screen.modelID, radix: 16))")

            if let current = ModeService.current(for: screen.displayID) {
                print("  active mode \(describe(current))")
                if !current.isNativeTiming {
                    print("  !! active mode is not the panel's native timing — macOS synthesized it")
                }
            }
            if let native = ModeService.nativeMode(for: screen.displayID) {
                print("  native mode \(describe(native))")
            }

            if screen.supportsDDC {
                print("  DDC         \(ddc[screen.displayID] ?? "no response")")
            }

            // Which route Lithe's brightness slider would take on this display.
            if let raw = SystemBrightness.get(screen.displayID) {
                print("  backlight   system, \(Int((raw * 100).rounded()))%")
            } else if screen.supportsDDC, ddc[screen.displayID]?.contains("brightness") == true {
                print("  backlight   DDC")
            } else {
                print("  backlight   none (picture dimming only)")
            }

            let setKey = DisplaySetKey(screens)
            if let link = LinkInfo.link(for: screen.uuid, in: setKey) {
                print("  link        \(link.label)")
            }
            if let bits = LinkInfo.framebufferBitsPerChannel(for: screen.displayID) {
                print("  framebuffer \(bits)-bit per channel")
            }

            let modes = ModeService.modes(for: screen.displayID)
            print("  \(modes.count) modes:")
            for mode in modes {
                print("    \(describe(mode))")
            }
            print("")
        }
    }

    /// Blocks on each DDC round trip deliberately: `--dump` is a one-shot command
    /// with no run loop to await on.
    private static func probeDDC(_ screens: [ScreenInfo]) -> [CGDirectDisplayID: String] {
        guard DDCService.shared.isSupported else { return [:] }

        var result: [CGDirectDisplayID: String] = [:]

        for screen in screens where screen.supportsDDC {
            let box = Box()
            let semaphore = DispatchSemaphore(value: 0)
            let displayID = screen.displayID

            Task.detached {
                let brightness = await DDCService.shared.read(.brightness, from: displayID)
                let contrast = await DDCService.shared.read(.contrast, from: displayID)

                var parts: [String] = []
                if let brightness {
                    parts.append("brightness \(brightness.percent)% (\(brightness.current)/\(brightness.max))")
                }
                if let contrast {
                    parts.append("contrast \(contrast.percent)% (\(contrast.current)/\(contrast.max))")
                }
                box.value = parts.isEmpty ? "no response" : parts.joined(separator: ", ")
                semaphore.signal()
            }

            if semaphore.wait(timeout: .now() + 5) == .timedOut {
                result[displayID] = "timed out"
            } else {
                result[displayID] = box.value
            }
        }

        return result
    }

    /// Carries one string across the async boundary without tripping the
    /// concurrency checker.
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = "no response"

        var value: String {
            get { lock.lock(); defer { lock.unlock() }; return storage }
            set { lock.lock(); storage = newValue; lock.unlock() }
        }
    }

    private static func describe(_ mode: ScreenMode) -> String {
        var flags: [String] = []
        if mode.isHiDPI { flags.append("HiDPI") }
        if mode.isNativeTiming { flags.append("native") }
        if mode.isHidden { flags.append("hidden") }
        if mode.isExtended { flags.append("skylight-only") }
        if mode.isStretched { flags.append("stretched") }
        if !mode.isSafe { flags.append("unverified") }

        let size = "\(mode.resolutionLabel) (\(mode.pixelLabel) px)".padding(
            toLength: 34, withPad: " ", startingAt: 0
        )
        let rate = mode.refreshLabel.padding(toLength: 8, withPad: " ", startingAt: 0)
        return "\(size) \(rate) [\(flags.joined(separator: ","))] id=\(mode.id)"
    }
}
