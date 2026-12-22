import AppKit
import LitheUI

/// "Something is wrong": what Lithe knows about this Mac on the pasteboard, and
/// a GitHub issue with the versions already filled in.
///
/// Nothing is sent. The text goes to the pasteboard, the browser opens a form,
/// and the person reads both before anything leaves the Mac.
@MainActor
enum IssueReport {

    static func copy() async {
        let text = await Diagnostics.report()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func openIssue() async {
        await copy()
        NSWorkspace.shared.open(url)
    }

    /// The field names are the ids in `.github/ISSUE_TEMPLATE/bug.yml`. The
    /// report itself stays off the address: it is long, and it is for the
    /// person to read first.
    private static var url: URL {
        var parts = URLComponents(url: Links.newIssue, resolvingAgainstBaseURL: false)
        parts?.queryItems = [
            URLQueryItem(name: "template", value: "bug.yml"),
            URLQueryItem(name: "version", value: "\(AppVersion.short) (\(AppVersion.build))"),
            URLQueryItem(name: "macos", value: Diagnostics.systemVersion),
            URLQueryItem(name: "mac", value: Diagnostics.model),
        ]
        return parts?.url ?? Links.newIssue
    }
}
