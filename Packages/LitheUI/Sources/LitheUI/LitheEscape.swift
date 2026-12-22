import AppKit
import SwiftUI

extension View {

    /// Escape while a text field in this view has the keyboard.
    ///
    /// A cancel button's shortcut is not enough there: the field takes the key
    /// first and does nothing with it, so a sheet that opens with its name field
    /// focused could not be closed from the keyboard. A key that is in the
    /// middle of composing a character keeps its meaning.
    public func litheEscape(_ action: @escaping () -> Void) -> some View {
        modifier(LitheEscapeModifier(action: action))
    }
}

private struct LitheEscapeModifier: ViewModifier {

    let action: () -> Void
    @State private var monitor: Any?

    private static let escape: UInt16 = 53

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.keyCode == Self.escape,
                          let editor = event.window?.firstResponder as? NSTextView,
                          !editor.hasMarkedText()
                    else { return event }
                    action()
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
