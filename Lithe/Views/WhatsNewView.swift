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
        version.hasPrefix("1.3")
    }

    static let items: [Item] = [
        Item(id: "edges", symbol: "rectangle.and.hand.point.up.left"),
        Item(id: "jobs", symbol: "square.on.square"),
        Item(id: "feel", symbol: "hand.tap"),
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
