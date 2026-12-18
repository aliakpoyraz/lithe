import SwiftUI

// MARK: - Card

/// A glass card: a heading with the card's mark, rows with hairlines between
/// them, and an optional line of explanation at the bottom. What the window's
/// pages are made of.
public struct LitheCard<Trailing: View, Content: View>: View {

    private let title: String?
    private let symbol: String?
    private let footer: String?
    private let trailing: Trailing
    private let content: Content

    public init(
        _ title: String? = nil,
        symbol: String? = nil,
        footer: String? = nil,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.symbol = symbol
        self.footer = footer
        self.trailing = trailing()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if title != nil || symbol != nil {
                HStack(spacing: LitheDesign.s) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(LitheDesign.symbolFont)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: LitheDesign.iconColumn)
                    }
                    if let title {
                        Text(title)
                            .font(LitheDesign.headingFont)
                            .lineLimit(1)
                    }
                    Spacer(minLength: LitheDesign.s)
                    trailing
                }
                .padding(.top, LitheDesign.s)
                .padding(.bottom, LitheDesign.xs)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }

            LitheRows { content }

            if let footer {
                Text(footer)
                    .litheFootnote()
                    .padding(.top, LitheDesign.xs)
            }
        }
        .padding(.horizontal, LitheDesign.l)
        .padding(.top, LitheDesign.s)
        .padding(.bottom, LitheDesign.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous))
    }
}

extension LitheCard where Trailing == EmptyView {
    public init(
        _ title: String? = nil,
        symbol: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title, symbol: symbol, footer: footer, trailing: { EmptyView() }, content: content)
    }
}

// MARK: - Rows

/// Stacks its children with a hairline between each two, the way a grouped
/// list separates rows. Children that are absent (an `if` that is false)
/// leave no line behind.
public struct LitheRows<Content: View>: View {

    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        _VariadicView.Tree(RowsRoot()) { content }
    }

    private struct RowsRoot: _VariadicView_MultiViewRoot {
        func body(children: _VariadicView.Children) -> some View {
            let last = children.last?.id
            return VStack(alignment: .leading, spacing: 0) {
                ForEach(children) { child in
                    child
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if child.id != last {
                        Divider()
                    }
                }
            }
        }
    }
}

// MARK: - Grid

/// Lays cards out in two columns when there is room and in one when there is
/// not. Each card goes to the shorter column, so the two stay level; a card
/// marked `litheFullWidth()` spans both, below everything before it.
public struct LitheCardGrid: Layout {

    private let spacing: CGFloat
    private let minColumnWidth: CGFloat

    public init(spacing: CGFloat = LitheDesign.l, minColumnWidth: CGFloat = LitheDesign.cardColumnMin) {
        self.spacing = spacing
        self.minColumnWidth = minColumnWidth
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (minColumnWidth * 2 + spacing)
        let frames = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [CGRect] {
        LitheCardGrid.arrange(
            width: width,
            spacing: spacing,
            minColumnWidth: minColumnWidth,
            items: subviews.map { subview in
                LitheCardGrid.Item(fullWidth: subview[LitheFullWidthKey.self]) { width in
                    subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
                }
            }
        )
    }

    /// One card as the arrangement sees it: whether it spans, and how tall it
    /// is at a given width.
    public struct Item {
        public let fullWidth: Bool
        public let height: (CGFloat) -> CGFloat

        public init(fullWidth: Bool, height: @escaping (CGFloat) -> CGFloat) {
            self.fullWidth = fullWidth
            self.height = height
        }
    }

    /// The arrangement itself, separate from SwiftUI so it can be tested.
    public static func arrange(width: CGFloat, spacing: CGFloat, minColumnWidth: CGFloat, items: [Item]) -> [CGRect] {
        let twoColumns = width >= minColumnWidth * 2 + spacing
        let columnWidth = twoColumns ? (width - spacing) / 2 : width
        // The bottom of each column; nil while it is still empty.
        var bottoms: [CGFloat?] = [nil, nil]
        var frames: [CGRect] = []

        func top(after bottom: CGFloat?) -> CGFloat {
            bottom.map { $0 + spacing } ?? 0
        }

        for item in items {
            if item.fullWidth || !twoColumns {
                let lowest = bottoms.compactMap { $0 }.max()
                let y = top(after: lowest)
                let height = item.height(width)
                frames.append(CGRect(x: 0, y: y, width: width, height: height))
                bottoms = [y + height, y + height]
            } else {
                let column = (bottoms[1] ?? -1) < (bottoms[0] ?? -1) ? 1 : 0
                let y = top(after: bottoms[column])
                let height = item.height(columnWidth)
                let x = column == 0 ? 0 : columnWidth + spacing
                frames.append(CGRect(x: x, y: y, width: columnWidth, height: height))
                bottoms[column] = y + height
            }
        }
        return frames
    }
}

private struct LitheFullWidthKey: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    /// Spans both columns of a `LitheCardGrid`.
    public func litheFullWidth() -> some View {
        layoutValue(key: LitheFullWidthKey.self, value: true)
    }

    /// A line of explanation under a control or at the foot of a card. Only
    /// on pages that scroll: it takes the height its words need.
    public func litheFootnote() -> some View {
        font(LitheDesign.captionFont)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A recessed well that holds a set of rows inside a glass surface.
    public func litheGroup() -> some View {
        background(LitheDesign.wash, in: RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous))
    }

    /// Inner padding of one row inside a group.
    public func litheRowPadding() -> some View {
        padding(.horizontal, LitheDesign.m).padding(.vertical, LitheDesign.s)
    }
}
