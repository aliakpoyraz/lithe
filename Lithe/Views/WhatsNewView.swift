import SwiftUI
import LitheUI

/// What a version brought, for the page behind "What's new".
enum WhatsNew {

    struct Item: Identifiable {
        let id: String
        let symbol: String
        var title: String { L10n.t("news.\(id).title") }
        var body: String { L10n.t("news.\(id).body") }
    }

    /// The versions this list is about. A fix release in the same line has
    /// nothing of its own to announce.
    static func covers(_ version: String) -> Bool {
        version.hasPrefix("1.2")
    }

    static let items: [Item] = [
        Item(id: "keys", symbol: "keyboard"),
        Item(id: "input", symbol: "rectangle.2.swap"),
        Item(id: "schedule", symbol: "sunset"),
        Item(id: "hud", symbol: "sun.max"),
        Item(id: "arrangement", symbol: "rectangle.3.group"),
        Item(id: "displays", symbol: "rotate.right"),
        Item(id: "settings", symbol: "square.and.arrow.up"),
        Item(id: "report", symbol: "ladybug"),
    ]
}

/// The list itself, as a sheet on the window.
struct WhatsNewView: View {

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.l) {
            Text(L10n.t("news.title", AppVersion.short))
                .font(LitheDesign.bigFont)
                .accessibilityAddTraits(.isHeader)

            ScrollView {
                VStack(alignment: .leading, spacing: LitheDesign.m) {
                    ForEach(WhatsNew.items) { item in
                        HStack(alignment: .top, spacing: LitheDesign.m) {
                            Image(systemName: item.symbol)
                                .font(LitheDesign.bubbleSymbolFont)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: LitheDesign.xxl)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                                Text(item.title).font(LitheDesign.headingFont)
                                Text(item.body)
                                    .font(LitheDesign.smallFont)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: LitheDesign.modeHeight)

            HStack {
                Link(L10n.t("news.all"), destination: Links.releases)
                    .font(LitheDesign.smallFont)
                Spacer()
                Button(L10n.t("news.done")) { dismiss() }
                    .litheButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(LitheDesign.xl)
        .frame(width: LitheDesign.welcomeWidth)
        .onAppear { Launch.shared.newsSeen() }
    }
}
