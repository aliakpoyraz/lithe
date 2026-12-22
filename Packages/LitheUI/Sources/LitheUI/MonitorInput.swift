import Foundation

/// One of a monitor's inputs: what its owner calls it and the code the monitor
/// knows it by.
///
/// The codes are standard on paper only. USB-C has none at all, and several
/// makers number their ports their own way, so both halves can be edited.
public struct MonitorInput: Codable, Equatable, Hashable, Identifiable, Sendable {

    public var id: UUID
    public var name: String
    /// The value of VCP feature 0x60.
    public var code: Int
    /// Offered in the panel and by the shortcut. A port with nothing plugged in
    /// is a black screen waiting to be clicked.
    public var isShown: Bool

    public init(id: UUID = UUID(), name: String, code: Int, isShown: Bool = true) {
        self.id = id
        self.name = name
        self.code = code
        self.isShown = isShown
    }

    public static let codes = 1...255

    /// A list can come from a settings file somebody else wrote.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let code = try box.decode(Int.self, forKey: .code)
        guard Self.codes.contains(code) else {
            throw DecodingError.dataCorruptedError(forKey: .code, in: box, debugDescription: "not an input code: \(code)")
        }
        self.init(
            id: try box.decode(UUID.self, forKey: .id),
            name: try box.decode(String.self, forKey: .name),
            code: code,
            isShown: try box.decode(Bool.self, forKey: .isShown)
        )
    }

    /// `0x0F`, the way monitor manuals write it.
    public static func text(for code: Int) -> String { String(format: "0x%02X", code & 0xFF) }

    /// Reads `0x0F`, `0f` with a letter in it, or a plain `15`.
    public static func code(from text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        let value: Int?
        if text.hasPrefix("0x") {
            value = Int(text.dropFirst(2), radix: 16)
        } else {
            value = Int(text) ?? Int(text, radix: 16)
        }
        return value.flatMap { codes.contains($0) ? $0 : nil }
    }

    /// What a monitor nobody has edited starts with.
    public static let standard: [MonitorInput] = [
        ("DP 1", 0x0F, true), ("DP 2", 0x10, false), ("HDMI 1", 0x11, true), ("HDMI 2", 0x12, true), ("USB-C", 0x1B, true),
    ].map { MonitorInput(id: stableID($0.1), name: $0.0, code: $0.1, isShown: $0.2) }

    /// The same from one launch to the next, so an unedited list stays equal to
    /// itself.
    private static func stableID(_ code: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", code)) ?? UUID()
    }
}

extension Array where Element == MonitorInput {

    /// The low byte is the input; some monitors put something of their own in
    /// the high one.
    public func matching(code: Int) -> MonitorInput? {
        first { $0.code == code & 0xFF }
    }

    /// What to offer: the shown inputs, and the one in use even if it is not
    /// one of them.
    public func offered(current: Int?) -> [MonitorInput] {
        let active = current.flatMap(matching(code:))
        return filter { $0.isShown || $0.id == active?.id }
    }

    /// Where the shortcut goes: the next shown input after the one in use,
    /// around the end. Nil when there is nowhere else to go.
    public func next(after current: Int?) -> MonitorInput? {
        let shown = filter(\.isShown)
        guard let current = current.map({ $0 & 0xFF }) else { return shown.first }
        guard let index = shown.firstIndex(where: { $0.code == current }) else { return shown.first }
        let next = shown[(index + 1) % shown.count]
        return next.code == current ? nil : next
    }
}
