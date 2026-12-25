import AppKit
import LitheUI
import UniformTypeIdentifiers

/// Moves between the tabs of the browser in front, with the keys it has for it.
///
/// The keys go to the browser alone and not through the keyboard, so no other
/// app's shortcut gets in between. macOS asks for the Accessibility permission
/// for that.
@MainActor
enum BrowserTabs {

    /// The app in front, if it is a browser: something that opens both web
    /// addresses and web pages. No list of names, so a new one works too.
    static var front: NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication, let url = app.bundleURL?.standardizedFileURL,
              let web = URL(string: "https://example.com")
        else { return nil }
        let workspace = NSWorkspace.shared
        let opens: ([URL]) -> Bool = { list in
            list.contains { $0.standardizedFileURL == url || Bundle(url: $0)?.bundleIdentifier == app.bundleIdentifier }
        }
        return opens(workspace.urlsForApplications(toOpen: web)) && opens(workspace.urlsForApplications(toOpen: .html))
            ? app : nil
    }

    /// - Parameter count: how many tabs, backwards when negative.
    static func move(_ count: Int, in app: NSRunningApplication) {
        let press = TabKeys(browser: app.bundleIdentifier ?? "").press(forward: count > 0)
        let source = CGEventSource(stateID: .privateState)
        for _ in 0..<abs(count) {
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: press.key, keyDown: isDown) else { return }
                event.flags = press.flags
                event.postToPid(app.processIdentifier)
            }
        }
    }
}
