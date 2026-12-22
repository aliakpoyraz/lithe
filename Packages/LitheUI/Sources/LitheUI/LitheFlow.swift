import SwiftUI

/// Chips side by side, onto a new line when the next one does not fit. For
/// names of any length: a row would cut the third one off.
public struct LitheFlow: Layout {

    private let spacing: CGFloat

    public init(spacing: CGFloat = LitheDesign.s) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { size(of: $0, in: proposal.width) }
        let frames = Self.arrange(sizes, width: proposal.width ?? .infinity, spacing: spacing)
        let used = frames.reduce(CGRect.zero) { $0.union($1) }
        return CGSize(width: proposal.width ?? used.width, height: used.height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { size(of: $0, in: bounds.width) }
        for (view, frame) in zip(subviews, Self.arrange(sizes, width: bounds.width, spacing: spacing)) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// A name longer than the line is cut to the line, not run past it.
    private func size(of view: LayoutSubview, in width: CGFloat?) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        guard let width, ideal.width > width else { return ideal }
        return CGSize(width: width, height: view.sizeThatFits(.init(width: width, height: nil)).height)
    }

    static func arrange(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            line = max(line, size.height)
        }
        return frames
    }
}
