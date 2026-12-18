import Foundation

/// The rules for bringing an existing setup into this app's own places: which
/// preferences travel and how files are copied.
///
/// Kept free of any particular location so it runs against temporary folders
/// and throwaway values in tests. The app decides where things come from; this
/// decides what is safe to do with them.
///
/// Two promises hold throughout: nothing already written in the new place is
/// replaced, and the source is never changed.
public enum CarryOver {

    // MARK: Preferences

    /// One place preferences can be read from.
    public struct PreferenceSource {
        public let values: [String: Any]
        /// The only keys worth taking from this source; nil takes every key.
        public let keys: Set<String>?

        public init(values: [String: Any], keys: Set<String>? = nil) {
            self.values = values
            self.keys = keys
        }
    }

    /// The values to write into the new place.
    ///
    /// A key the new place already has is never touched, whatever the sources
    /// say. Otherwise the first source that has the key wins, so sources go in
    /// newest first. Keys in `excluded` never travel: bookkeeping a source kept
    /// for itself means nothing here.
    public static func preferences(
        from sources: [PreferenceSource],
        existing: Set<String>,
        excluded: Set<String> = []
    ) -> [String: Any] {
        var result: [String: Any] = [:]
        for source in sources {
            for (key, value) in source.values {
                guard !existing.contains(key), !excluded.contains(key), result[key] == nil else { continue }
                if let allowed = source.keys, !allowed.contains(key) { continue }
                result[key] = value
            }
        }
        return result
    }

    // MARK: Files

    /// What a copy did, by path relative to the folders involved.
    public struct FileReport: Equatable, Sendable {
        /// Copied into the new place.
        public var copied: [String] = []
        /// Already present in the new place, so left alone.
        public var kept: [String] = []
        /// Could not be copied. The source is still there.
        public var failed: [String] = []

        public init() {}
    }

    /// Copies every regular file under `source` to the same relative path under
    /// `destination`.
    ///
    /// A file that already exists at the destination is kept as it is: it was
    /// written by this app and is newer than anything being carried over. The
    /// source is only read, never moved or deleted, so a failure halfway loses
    /// nothing. A missing source is not an error — there is simply nothing to
    /// carry. Links and other special files are skipped.
    public static func copyFiles(
        from source: URL,
        to destination: URL,
        fileManager: FileManager = .default
    ) -> FileReport {
        var report = FileReport()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let walker = fileManager.enumerator(atPath: source.path)
        else { return report }

        var files: [String] = []
        while let relative = walker.nextObject() as? String {
            guard (walker.fileAttributes?[.type] as? FileAttributeType) == .typeRegular else { continue }
            files.append(relative)
        }

        for relative in files.sorted() {
            let from = source.appendingPathComponent(relative)
            let to = destination.appendingPathComponent(relative)
            if fileManager.fileExists(atPath: to.path) {
                report.kept.append(relative)
                continue
            }
            do {
                try fileManager.createDirectory(
                    at: to.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try fileManager.copyItem(at: from, to: to)
                report.copied.append(relative)
            } catch {
                report.failed.append(relative)
            }
        }
        return report
    }
}
