import AppKit
import SwiftUI

// Lithe's own secondary surfaces — confirmations, sheets, floating panels —
// in the same glass as the window and the panel. Menus and pop-up buttons
// stay the system's: from macOS 26 they are glass already, and a copy of a
// native menu is worse than the menu.

// MARK: - Dialog

/// A question in a glass card: a tinted mark, the question, what it means,
/// and the answers. Used in place of the system's confirmation sheet, which
/// arrived as a grey slab over the glass.
public struct LitheDialog<Actions: View>: View {

    private let title: String
    private let message: String?
    private let symbol: String
    private let tone: LitheTone
    private let actions: Actions

    public init(
        _ title: String,
        message: String? = nil,
        symbol: String,
        tone: LitheTone = .accent,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.message = message
        self.symbol = symbol
        self.tone = tone
        self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: LitheDesign.m) {
            LitheBubbleFace(symbol: symbol, isOn: true, tone: tone)
            Text(title)
                .font(LitheDesign.titleFont)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(message)
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: LitheDesign.s) {
                actions
            }
            .controlSize(.large)
            .padding(.top, LitheDesign.xs)
        }
        .padding(LitheDesign.xl)
        .frame(width: LitheDesign.promptWidth)
        .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.panelRadius, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: LitheDesign.xl, y: LitheDesign.s)
    }
}

extension View {

    /// Asks before something that moves files, as a glass dialog over this
    /// view. Escape cancels; the destructive answer is never the default, so
    /// Return cannot take it by accident.
    public func litheConfirmation(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        symbol: String = "trash",
        confirm: String,
        cancel: String,
        destructive: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        overlay {
            if isPresented.wrappedValue {
                ZStack {
                    Color.black.opacity(0.18)
                        .contentShape(Rectangle())
                        .onTapGesture { isPresented.wrappedValue = false }
                    LitheDialog(title, message: message, symbol: symbol, tone: destructive ? .bad : .accent) {
                        Button {
                            isPresented.wrappedValue = false
                        } label: {
                            Text(cancel).frame(maxWidth: .infinity)
                        }
                        .keyboardShortcut(.cancelAction)
                        .litheButtonStyle()

                        Button(role: destructive ? .destructive : nil) {
                            isPresented.wrappedValue = false
                            action()
                        } label: {
                            Text(confirm).frame(maxWidth: .infinity)
                        }
                        .litheButtonStyle(prominent: true)
                        .tint(destructive ? LitheTone.bad.color : nil)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(LitheDesign.spring, value: isPresented.wrappedValue)
    }
}

// MARK: - Floating glass window

/// Hosts SwiftUI in a borderless, clear window on a slab of glass, and keeps
/// the window the size SwiftUI asks for. SwiftUI's own glass drawn straight
/// into a clear window came out as grey blocks with black rims, so the glass
/// is the AppKit slab and the SwiftUI content sits on it.
@MainActor
public final class LitheGlassHostingController<Content: View>: NSViewController {

    private let hosting: NSHostingController<Content>
    private let cornerRadius: CGFloat
    private var observation: NSKeyValueObservation?

    public init(rootView: Content, cornerRadius: CGFloat = LitheDesign.panelRadius) {
        hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        self.cornerRadius = cornerRadius
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func loadView() {
        addChild(hosting)
        view = LitheGlass.backdrop(holding: hosting.view, cornerRadius: cornerRadius)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        observation = hosting.observe(\.preferredContentSize, options: [.initial, .new]) { [weak self] hosting, _ in
            Task { @MainActor in
                guard let self else { return }
                self.preferredContentSize = hosting.preferredContentSize
                self.view.window?.setContentSize(hosting.preferredContentSize)
                self.view.window?.invalidateShadow()
            }
        }
    }
}
