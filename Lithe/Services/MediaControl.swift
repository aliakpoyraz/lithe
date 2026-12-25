import Foundation
import LitheUI

/// Tells whatever is playing to skip or to change the track, as the buttons in
/// Control Center do.
///
/// Browsers and most music players have no "skip a few seconds", but all of them
/// can be told which second to go to. For that the present one has to be known,
/// and macOS only tells its own programs. `osascript` is one of them, so it is
/// asked, once at the start of a slide. Where even that says nothing, the plain
/// skip command is sent and the player may or may not understand it.
enum MediaControl {

    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool

    private enum Command {
        static let next: UInt32 = 4
        static let previous: UInt32 = 5
        static let skipForward: UInt32 = 17
        static let skipBackward: UInt32 = 18
    }

    static let secondsPerSkip = 5

    private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY
    ).map { UInt(bitPattern: $0) }

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        framework.flatMap { dlsym(UnsafeMutableRawPointer(bitPattern: $0), name) }
    }

    private static func send(_ command: UInt32, _ options: [String: Any]? = nil) {
        guard let function = symbol("MRMediaRemoteSendCommand") else { return }
        _ = unsafeBitCast(function, to: Send.self)(command, options as CFDictionary?)
    }

    // MARK: Going to a second

    /// Only numbers are read: what is playing is none of Lithe's business.
    private static let question = """
        ObjC.import('Foundation');
        $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
        const info = $.NSClassFromString('MRNowPlayingRequest').localNowPlayingItem.nowPlayingInfo;
        const get = name => info.valueForKey('kMRMediaRemoteNowPlayingInfo' + name);
        JSON.stringify({
            elapsed: ObjC.unwrap(get('ElapsedTime')),
            duration: ObjC.unwrap(get('Duration')),
            rate: ObjC.unwrap(get('PlaybackRate')),
            at: get('Timestamp').timeIntervalSince1970
        });
        """

    private struct Answer: Decodable {
        let elapsed: Double
        let duration: Double
        let rate: Double?
        let at: Double
    }

    static func position() async -> PlaybackPosition? {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-l", "JavaScript", "-e", question]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if process.isRunning { process.terminate() }
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
            return PlaybackPosition(
                elapsed: answer.elapsed, duration: answer.duration, rate: answer.rate ?? 1,
                at: Date(timeIntervalSince1970: answer.at)
            )
        }.value
    }

    static func go(to second: Double) {
        guard let function = symbol("MRMediaRemoteSetElapsedTime") else { return }
        unsafeBitCast(function, to: (@convention(c) (Double) -> Void).self)(second)
    }

    // MARK: Commands

    /// Skips `count` times five seconds, backwards when negative.
    static func skip(_ count: Int) {
        guard count != 0, let key = symbol("kMRMediaRemoteOptionSkipInterval")?
            .assumingMemoryBound(to: Optional<Unmanaged<CFString>>.self).pointee?.takeUnretainedValue() as String?
        else { return }
        send(count > 0 ? Command.skipForward : Command.skipBackward, [key: abs(count) * secondsPerSkip])
    }

    static func changeTrack(forward: Bool) {
        send(forward ? Command.next : Command.previous)
    }
}
