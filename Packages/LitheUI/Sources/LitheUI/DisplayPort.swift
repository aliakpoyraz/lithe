import Foundation

/// Which of the chip's display outputs a device tree path belongs to.
///
/// A display and the endpoint that talks to its monitor sit in different
/// branches of the tree and share only this: the output's name, `dispext0`.
public enum DisplayPort {

    /// - `…/dispext0@B0000000/IOMobileFramebufferShim`, a display
    /// - `…/dispext0:dcpav-service-epic:0/DCPAVServiceProxy`, its endpoint
    /// - `…/dcpext@…/DCPAVServiceProxy`, an endpoint on chips with one output,
    ///   where only the coprocessor above it is named
    public static func name(in path: String) -> String? {
        if let match = path.firstMatch(of: #//(disp(?:ext)?\d+)[@:]/#) { return String(match.1) }
        guard let match = path.firstMatch(of: #//dcp(ext)?(\d*)[@:]/#) else { return nil }
        return "disp" + (match.1 ?? "") + (match.2.isEmpty ? "0" : match.2)
    }
}
