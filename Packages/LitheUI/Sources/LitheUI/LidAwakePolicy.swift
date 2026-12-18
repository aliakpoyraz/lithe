import Foundation

/// The rules behind "stay awake with the lid closed", kept apart from the
/// password prompt and the files so they can be tested.
///
/// On battery macOS sleeps the moment the lid closes, external display or not,
/// and no power assertion holds it off. The one switch that does is
/// `pmset disablesleep 1`: root only, and it survives a reboot. So most of
/// what is here is about the way back. The same password that turns it on
/// also starts a small root watchdog that turns it off again when Lithe asks
/// (a file appears), when Lithe is gone (quit, crash, kill), or when the
/// battery runs low — none of which may depend on someone being there to type
/// a password, because the lid is closed.
public enum LidAwakePolicy {

    /// Battery levels the person can pick from: two to four options, so a
    /// segmented control.
    public static let thresholds = [5, 10, 20, 30]
    public static let defaultThreshold = 10

    // MARK: Reading pmset

    /// Whether `pmset -g` shows sleep as disabled.
    ///
    /// `SleepDisabled` is listed under the system-wide settings only once it
    /// has been set, so its absence from a readable listing means off. `nil`
    /// when there was nothing to read at all.
    public static func sleepDisabled(inPmsetOutput output: String) -> Bool? {
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.first == "SleepDisabled" else { continue }
            guard fields.count > 1, let value = Int(fields[1]) else { return nil }
            return value != 0
        }
        return false
    }

    // MARK: Battery

    /// Time to give the machine its sleep back. Only on battery: on mains power
    /// there is nothing to run out of.
    public static func shouldLetGo(onBattery: Bool, percent: Int?, threshold: Int) -> Bool {
        guard onBattery, let percent else { return false }
        return percent < threshold
    }

    // MARK: Recovery

    public enum Recovery: Equatable, Sendable {
        /// Not Lithe's to touch, or nothing can be told: hands off.
        case nothing
        /// Lithe set it and it is already back to normal: drop the record.
        case forget
        /// Lithe set it, nothing of Lithe's is holding it, and it is still on.
        case revert
    }

    /// What to do at launch about a lid setting left behind.
    ///
    /// Only Lithe's own record counts: `SleepDisabled` on without one is the
    /// person's own choice, or another tool's, and stays exactly as it is.
    public static func recovery(hasRecord: Bool, ownerAlive: Bool, sleepDisabled: Bool?) -> Recovery {
        guard hasRecord, !ownerAlive, let sleepDisabled else { return .nothing }
        return sleepDisabled ? .revert : .forget
    }

    // MARK: Commands

    /// What the root watchdog watches.
    public struct Watch: Sendable {
        public var pmset: String
        /// Lithe's process, and the executable `ps` must report for it — a bare
        /// PID could be handed to something else after a crash.
        public var pid: Int32
        public var executable: String
        /// The file whose appearance means "turn it back off".
        public var releaseFile: String
        public var threshold: Int
        /// Seconds between looks.
        public var interval: Int
        /// Looks between battery readings; `pmset -g batt` is a process start.
        public var batteryEvery: Int

        public init(
            pmset: String = "/usr/bin/pmset",
            pid: Int32,
            executable: String,
            releaseFile: String,
            threshold: Int,
            interval: Int = 2,
            batteryEvery: Int = 15
        ) {
            self.pmset = pmset
            self.pid = pid
            self.executable = executable
            self.releaseFile = releaseFile
            self.threshold = threshold
            self.interval = interval
            self.batteryEvery = batteryEvery
        }
    }

    /// Turns sleep off and leaves the watchdog running behind it.
    ///
    /// One line of `/bin/sh`, run as root. Everything that comes from outside —
    /// paths — is single-quoted; numbers are clamped. The watchdog reads no
    /// file's contents and runs nothing but `ps`, `pmset` and text tools, so a
    /// user-level process that can touch the release file can only ever make
    /// it give sleep back, never take it. Its output is cut loose from the
    /// caller, otherwise `do shell script` would wait for it forever.
    public static func engageCommand(_ watch: Watch) -> String {
        let pmset = shellQuoted(watch.pmset)
        let threshold = min(max(watch.threshold, 1), 100)
        let interval = max(watch.interval, 1)
        let every = max(watch.batteryEvery, 1)
        return "\(pmset) -a disablesleep 1 || exit 1; "
            + "( trap '' HUP; n=0; while :; do /bin/sleep \(interval); "
            + "[ -e \(shellQuoted(watch.releaseFile)) ] && break; "
            + "[ \"$(/bin/ps -p \(watch.pid) -o comm= 2>/dev/null)\" = \(shellQuoted(watch.executable)) ] || break; "
            + "n=$((n + 1)); "
            + "if [ \"$n\" -ge \(every) ]; then n=0; b=$(\(pmset) -g batt 2>/dev/null); "
            + "case \"$b\" in *'Battery Power'*) "
            + "p=$(echo \"$b\" | /usr/bin/grep -Eo '[0-9]+%' | /usr/bin/head -n 1 | /usr/bin/tr -d '%'); "
            + "[ -n \"$p\" ] && [ \"$p\" -lt \(threshold) ] && break;; esac; fi; "
            + "done; \(pmset) -a disablesleep 0 ) </dev/null >/dev/null 2>&1 &"
    }

    /// The fallback when no watchdog is left to ask: sleep back on, directly.
    public static func releaseCommand(pmset: String = "/usr/bin/pmset") -> String {
        "\(shellQuoted(pmset)) -a disablesleep 0"
    }

    /// AppleScript that runs `command` as root behind the system's own
    /// password dialog, with `prompt` saying why.
    public static func adminScript(command: String, prompt: String) -> String {
        "do shell script \(appleScriptLiteral(command)) with prompt \(appleScriptLiteral(prompt)) with administrator privileges"
    }

    // MARK: Quoting

    /// Single-quoted for `/bin/sh`: nothing inside is expanded.
    public static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// An AppleScript string literal.
    public static func appleScriptLiteral(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
