import XCTest
@testable import LitheUI

final class LidAwakePolicyTests: XCTestCase {

    // MARK: pmset

    func testSleepDisabledIsReadWhenListed() {
        let on = "System-wide power settings:\n SleepDisabled\t\t1\nCurrently in use:\n standby              1\n"
        XCTAssertEqual(LidAwakePolicy.sleepDisabled(inPmsetOutput: on), true)
        let off = "System-wide power settings:\n SleepDisabled\t\t0\nCurrently in use:\n"
        XCTAssertEqual(LidAwakePolicy.sleepDisabled(inPmsetOutput: off), false)
    }

    func testMissingLineMeansNotDisabled() {
        let output = "System-wide power settings:\nCurrently in use:\n standby              1\n sleep                1\n"
        XCTAssertEqual(LidAwakePolicy.sleepDisabled(inPmsetOutput: output), false)
    }

    func testNothingReadableIsUnknown() {
        XCTAssertNil(LidAwakePolicy.sleepDisabled(inPmsetOutput: ""))
        XCTAssertNil(LidAwakePolicy.sleepDisabled(inPmsetOutput: " \n"))
        XCTAssertNil(LidAwakePolicy.sleepDisabled(inPmsetOutput: " SleepDisabled\t\tyes\n"))
    }

    // MARK: Battery

    func testLetsGoOnlyOnBatteryBelowThreshold() {
        XCTAssertTrue(LidAwakePolicy.shouldLetGo(onBattery: true, percent: 9, threshold: 10))
        XCTAssertFalse(LidAwakePolicy.shouldLetGo(onBattery: true, percent: 10, threshold: 10))
        XCTAssertFalse(LidAwakePolicy.shouldLetGo(onBattery: false, percent: 3, threshold: 10))
        XCTAssertFalse(LidAwakePolicy.shouldLetGo(onBattery: true, percent: nil, threshold: 10))
    }

    func testDefaultThresholdIsOneOfTheChoices() {
        XCTAssertTrue(LidAwakePolicy.thresholds.contains(LidAwakePolicy.defaultThreshold))
        XCTAssertLessThanOrEqual(LidAwakePolicy.thresholds.count, 4)
    }

    // MARK: Recovery

    func testRecoveryOnlyTouchesWhatLitheSet() {
        XCTAssertEqual(LidAwakePolicy.recovery(hasRecord: false, ownerAlive: false, sleepDisabled: true), .nothing)
        XCTAssertEqual(LidAwakePolicy.recovery(hasRecord: true, ownerAlive: false, sleepDisabled: true), .revert)
        XCTAssertEqual(LidAwakePolicy.recovery(hasRecord: true, ownerAlive: false, sleepDisabled: false), .forget)
        XCTAssertEqual(LidAwakePolicy.recovery(hasRecord: true, ownerAlive: false, sleepDisabled: nil), .nothing)
        // Another running Lithe still holds it.
        XCTAssertEqual(LidAwakePolicy.recovery(hasRecord: true, ownerAlive: true, sleepDisabled: true), .nothing)
    }

    // MARK: Quoting

    func testShellQuotingSurvivesTheShell() throws {
        for text in ["plain", "with space", "it's", "$HOME `id` $(id) \"q\" \\ ;&|", "çğıöşü"] {
            let echoed = try run("/bin/sh", ["-c", "printf %s \(LidAwakePolicy.shellQuoted(text))"])
            XCTAssertEqual(echoed.output, text)
        }
    }

    func testAdminScriptCompiles() throws {
        let watch = LidAwakePolicy.Watch(
            pid: 123,
            executable: "/Applications/Lithe.app/Contents/MacOS/Lithe",
            releaseFile: "/Users/a \"b\"/it's/release",
            threshold: 10
        )
        let script = LidAwakePolicy.adminScript(
            command: LidAwakePolicy.engageCommand(watch),
            prompt: "Lithe \"kapak\" ayarını değiştirecek \\ test."
        )
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("lithe-lid-\(UUID().uuidString).scpt")
        defer { try? FileManager.default.removeItem(at: out) }
        // Compiled, never run.
        let result = try run("/usr/bin/osacompile", ["-o", out.path, "-e", script])
        XCTAssertEqual(result.status, 0, result.output)
    }

    func testEngageCommandIsValidShell() throws {
        let watch = LidAwakePolicy.Watch(pid: 1, executable: "/x/it's", releaseFile: "/tmp/a b/'c'", threshold: 500)
        let command = LidAwakePolicy.engageCommand(watch)
        XCTAssertTrue(command.contains("-lt 100 "), "threshold is clamped")
        XCTAssertEqual(try run("/bin/sh", ["-n", "-c", command]).status, 0)
        XCTAssertEqual(try run("/bin/sh", ["-n", "-c", LidAwakePolicy.releaseCommand()]).status, 0)
    }

    // MARK: Watchdog, run for real against a fake pmset

    /// Lithe gone: sleep comes back on its own.
    func testWatchdogLetsGoWhenLitheIsGone() throws {
        let rig = try Rig(battery: .ac)
        let finished = Process()
        finished.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try finished.run()
        finished.waitUntilExit()

        try rig.engage(pid: finished.processIdentifier, executable: "/usr/bin/true", threshold: 10)
        XCTAssertTrue(rig.waitFor("-a disablesleep 0"), rig.log)
        XCTAssertTrue(rig.log.hasPrefix("-a disablesleep 1\n"), rig.log)
    }

    /// Lithe alive and the battery fine: held until the release file appears.
    func testWatchdogHoldsUntilReleased() throws {
        let rig = try Rig(battery: .battery(percent: 50))
        try rig.engage(pid: ProcessInfo.processInfo.processIdentifier, executable: try ownExecutable(), threshold: 10)

        XCTAssertFalse(rig.waitFor("-a disablesleep 0", timeout: 3), rig.log)
        XCTAssertTrue(rig.log.contains("-g batt"), "battery was looked at: \(rig.log)")

        FileManager.default.createFile(atPath: rig.releaseFile.path, contents: nil)
        XCTAssertTrue(rig.waitFor("-a disablesleep 0"), rig.log)
    }

    /// Battery under the threshold: let go without anyone asking.
    func testWatchdogLetsGoOnLowBattery() throws {
        let rig = try Rig(battery: .battery(percent: 7))
        try rig.engage(pid: ProcessInfo.processInfo.processIdentifier, executable: try ownExecutable(), threshold: 10)
        XCTAssertTrue(rig.waitFor("-a disablesleep 0"), rig.log)
    }

    // MARK: Helpers

    private func ownExecutable() throws -> String {
        let ps = try run("/bin/ps", ["-p", "\(ProcessInfo.processInfo.processIdentifier)", "-o", "comm="])
        return ps.output.trimmingCharacters(in: .newlines)
    }

    /// A temporary folder — with a quote and a space in its name, so the
    /// quoting is exercised for real — holding a fake `pmset` that logs its
    /// arguments and reports a chosen power source.
    private struct Rig {
        enum Battery {
            case ac
            case battery(percent: Int)
        }

        let folder: URL
        let pmset: URL
        let logFile: URL
        let releaseFile: URL

        init(battery: Battery) throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("lithe lid's \(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            pmset = folder.appendingPathComponent("pmset")
            logFile = folder.appendingPathComponent("log")
            releaseFile = folder.appendingPathComponent("release")

            let report: String
            switch battery {
            case .ac:
                report = "Now drawing from 'AC Power'\\n -InternalBattery-0 (id=1)\\t100%%; charged;\\n"
            case .battery(let percent):
                report = "Now drawing from 'Battery Power'\\n -InternalBattery-0 (id=1)\\t\(percent)%%; discharging;\\n"
            }
            let script = """
            #!/bin/sh
            echo "$*" >> \(LidAwakePolicy.shellQuoted(logFile.path))
            if [ "$1" = "-g" ]; then printf "\(report)"; fi
            """
            try script.write(to: pmset, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pmset.path)
        }

        func engage(pid: Int32, executable: String, threshold: Int) throws {
            let watch = LidAwakePolicy.Watch(
                pmset: pmset.path,
                pid: pid,
                executable: executable,
                releaseFile: releaseFile.path,
                threshold: threshold,
                interval: 1,
                batteryEvery: 1
            )
            // `do shell script` runs its command the same way. It has to return
            // at once, with the watchdog left behind.
            let started = Date()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", LidAwakePolicy.engageCommand(watch)]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            _ = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            XCTAssertLessThan(Date().timeIntervalSince(started), 1, "the caller was kept waiting")
        }

        var log: String {
            (try? String(contentsOf: logFile, encoding: .utf8)) ?? ""
        }

        func waitFor(_ line: String, timeout: TimeInterval = 8) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if log.contains(line) { return true }
                Thread.sleep(forTimeInterval: 0.1)
            }
            return log.contains(line)
        }
    }

    private struct Ran {
        let status: Int32
        let output: String
    }

    @discardableResult
    private func run(_ path: String, _ arguments: [String]) throws -> Ran {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Ran(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}
