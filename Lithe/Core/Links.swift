import Foundation

/// Where Lithe lives on the web, in one place. The sidebar's footer, the
/// About popover and anything else that links out read from here, so a new
/// address is a one-line change.
enum Links {

    static let github = URL(string: "https://github.com/aliakpoyraz/lithe")!

    static let releases = URL(string: "https://github.com/aliakpoyraz/lithe/releases")!

    static let newIssue = URL(string: "https://github.com/aliakpoyraz/lithe/issues/new")!

    static let website = URL(string: "https://lithe.aliakpoyraz.com")!

    /// The README is the documentation.
    static let docs = URL(string: "https://github.com/aliakpoyraz/lithe#readme")!
}
