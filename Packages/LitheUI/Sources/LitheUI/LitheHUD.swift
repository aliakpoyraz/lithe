import SwiftUI

/// What the on-screen indicator says: one mark, one name, and either a level or
/// a line of detail.
public struct LitheHUDContent: Equatable, Sendable {

    /// A level on its scale, with the zones the slider for it has.
    public struct Level: Equatable, Sendable {
        public var value: Double
        public var range: ClosedRange<Double>
        /// Where the backlight runs out and the picture is darkened instead.
        public var zero: Double?

        public init(_ value: Double, in range: ClosedRange<Double>, zero: Double? = nil) {
            self.value = value
            self.range = range
            self.zero = zero
        }

        func fraction(of value: Double) -> Double {
            let span = range.upperBound - range.lowerBound
            guard span > 0 else { return 0 }
            return min(max((value - range.lowerBound) / span, 0), 1)
        }
    }

    public var symbol: String
    public var title: String
    public var value: String?
    public var detail: String?
    public var level: Level?
    /// Red is kept for one thing: a muted microphone.
    public var tone: LitheTone

    public init(
        symbol: String,
        title: String,
        value: String? = nil,
        detail: String? = nil,
        level: Level? = nil,
        tone: LitheTone = .neutral
    ) {
        self.symbol = symbol
        self.title = title
        self.value = value
        self.detail = detail
        self.level = level
        self.tone = tone
    }

    /// What VoiceOver reads out in place of the picture.
    public var spoken: String {
        [title, value, detail].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The indicator as drawn, without its window or its glass.
public struct LitheHUD: View {

    private let content: LitheHUDContent

    public init(_ content: LitheHUDContent) {
        self.content = content
    }

    public var body: some View {
        HStack(spacing: LitheDesign.m) {
            Image(systemName: content.symbol)
                .font(LitheDesign.bubbleSymbolFont)
                .foregroundStyle(content.tone == .neutral ? Color.primary : content.tone.color)
                .frame(width: LitheDesign.xl)
                .contentTransition(.symbolEffect(.replace))

            VStack(alignment: .leading, spacing: content.level == nil ? LitheDesign.xs / 2 : LitheDesign.s) {
                HStack(spacing: LitheDesign.s) {
                    Text(content.title)
                        .font(LitheDesign.headingFont)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let value = content.value {
                        Text(value)
                            .font(LitheDesign.headingFont.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                }
                if let level = content.level {
                    track(level)
                } else if let detail = content.detail {
                    Text(detail)
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, LitheDesign.l)
        .frame(width: LitheDesign.hudWidth, height: LitheDesign.hudHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spoken)
    }

    private func track(_ level: LitheHUDContent.Level) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let isBelow = level.zero.map { level.value < $0 } ?? false
            ZStack(alignment: .leading) {
                LitheDesign.wash
                Rectangle()
                    .fill(isBelow ? Color.secondary : Color.accentColor)
                    .frame(width: width * level.fraction(of: level.value))
                if let zero = level.zero, zero > level.range.lowerBound {
                    Hatch()
                        .stroke(LitheDesign.hatch, lineWidth: 1)
                        .frame(width: width * level.fraction(of: zero))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: LitheDesign.trackHeight)
        .animation(LitheDesign.motion, value: level.value)
    }
}
