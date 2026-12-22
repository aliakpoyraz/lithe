import SwiftUI
import LitheUI

/// The window's editor for the menu bar panel: the same layout the panel's
/// pencil edits, laid out as lists. A row is dragged by its handle to change
/// the order, its switch shows or hides it, and what is hidden waits under
/// Available rather than being lost.
struct MenuBarPage: View {

    private let store = PanelLayoutStore.shared
    @State private var reorder = PanelReorder()

    var body: some View {
        LitheCardGrid {
            card(.slider, title: L10n.t("menuBar.sliders"), symbol: "slider.horizontal.below.rectangle")
                .litheFullWidth()
            card(.toggle, title: L10n.t("menuBar.switches"), symbol: "circle.grid.2x2")
                .litheFullWidth()
            card(.subject, title: L10n.t("menuBar.subjects"), symbol: "rectangle.3.group")
                .litheFullWidth()

            HStack(alignment: .top, spacing: LitheDesign.m) {
                Text(L10n.t("menuBar.footer")).litheFootnote()
                Spacer(minLength: LitheDesign.s)
                Button(L10n.t("menuBar.restore")) {
                    withAnimation(LitheDesign.spring) { store.update { $0.reset() } }
                }
                .litheButtonStyle()
                .disabled(store.layout.isStandard)
            }
            .padding(.horizontal, LitheDesign.xs)
            .litheFullWidth()
        }
        .panelReorderSpace(reorder) { item in
            rowFace(item, isShown: store.layout.isVisible(item))
                .padding(.horizontal, LitheDesign.m)
                .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous), role: .control)
        }
    }

    private func card(_ kind: PanelItem.Kind, title: String, symbol: String) -> some View {
        let layout = store.layout
        let shown = layout.visible(kind)
        let waiting = layout.available(kind)
        return LitheCard(title, symbol: symbol) {
            Text(L10n.t("menuBar.shown", shown.count, shown.count + waiting.count))
                .font(LitheDesign.smallFont.monospacedDigit())
                .foregroundStyle(.secondary)
        } content: {
            ForEach(shown) { item in
                row(item, isShown: true, position: shown.firstIndex(of: item) ?? 0, count: shown.count)
            }
            if !waiting.isEmpty {
                // One block, so a shown row let go anywhere over it is hidden.
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.t("panel.edit.available"))
                        .font(LitheDesign.captionFont.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, LitheDesign.m)
                        .padding(.bottom, LitheDesign.xs)
                    ForEach(waiting) { item in
                        Divider()
                        row(item, isShown: false, position: 0, count: 0)
                    }
                }
                .panelAvailableZone(for: [kind])
            }
        }
    }

    private func row(_ item: PanelItem, isShown: Bool, position: Int, count: Int) -> some View {
        rowFace(item, isShown: isShown)
            .contentShape(Rectangle())
            .panelReorderable(item, reorder: reorder, store: store)
            .contextMenu {
                if isShown {
                    Button(L10n.t("menuBar.moveUp")) { move(item, earlier: true) }
                        .disabled(position == 0)
                    Button(L10n.t("menuBar.moveDown")) { move(item, earlier: false) }
                        .disabled(position >= count - 1)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(item.name)
            .accessibilityValue(item.detail)
            .accessibilityAction(named: L10n.t("menuBar.moveUp")) { move(item, earlier: true) }
            .accessibilityAction(named: L10n.t("menuBar.moveDown")) { move(item, earlier: false) }
    }

    /// The row as drawn, on the page and floating under the pointer.
    private func rowFace(_ item: PanelItem, isShown: Bool) -> some View {
        HStack(spacing: LitheDesign.m) {
            Image(systemName: "line.3.horizontal")
                .font(LitheDesign.symbolFont)
                .foregroundStyle(.tertiary)
                .frame(width: LitheDesign.iconColumn)
                .opacity(isShown ? 1 : 0)
                .accessibilityHidden(true)

            Image(systemName: item.symbol)
                .font(LitheDesign.symbolFont)
                .foregroundStyle(isShown ? Color.primary : Color.secondary)
                .frame(width: LitheDesign.roundButtonSize, height: LitheDesign.roundButtonSize)
                .background(LitheDesign.wash, in: Circle())

            VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                Text(item.name)
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(isShown ? Color.primary : Color.secondary)
                Text(item.detail)
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: LitheDesign.s)

            if !isShown {
                Button(L10n.t("menuBar.add")) { set(true, item) }
                    .buttonStyle(.borderless)
                    .font(LitheDesign.smallFont.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            LitheSwitch(Binding(get: { isShown }, set: { set($0, item) }), label: item.name)
        }
        .frame(minHeight: LitheDesign.rowHeight + LitheDesign.xs)
    }

    private func set(_ shown: Bool, _ item: PanelItem) {
        withAnimation(LitheDesign.spring) { store.update { $0.setVisible(shown, item) } }
    }

    private func move(_ item: PanelItem, earlier: Bool) {
        withAnimation(LitheDesign.spring) {
            store.update { earlier ? $0.moveEarlier(item) : $0.moveLater(item) }
        }
    }
}
