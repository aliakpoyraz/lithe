import SwiftUI

/// A day of brightness in 24 columns, one for each hour. A solid column is
/// backlight; a hatched one is the stretch under zero, drawn the way the slider
/// draws it. The hour it is now carries the accent.
public struct LitheDayChart: View {

    private let hours: [Double]
    private let now: Int?
    private let sunrise: Double?
    private let sunset: Double?
    private let summary: String

    /// - Parameters:
    ///   - hours: 24 levels on Lithe's own scale.
    ///   - now: the present hour, nil to mark none.
    ///   - sunrise: minutes after midnight.
    ///   - summary: what the picture says, for VoiceOver.
    public init(hours: [Double], now: Int?, sunrise: Double?, sunset: Double?, summary: String) {
        self.hours = hours
        self.now = now
        self.sunrise = sunrise
        self.sunset = sunset
        self.summary = summary
    }

    public var body: some View {
        VStack(spacing: LitheDesign.xs) {
            GeometryReader { geometry in
                HStack(alignment: .bottom, spacing: LitheDesign.xs / 2) {
                    ForEach(Array(hours.enumerated()), id: \.offset) { hour, level in
                        column(level, isNow: hour == now)
                            .frame(height: geometry.size.height * Self.share(of: level))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: LitheDesign.dayChartHeight)

            axis
        }
        .accessibilityElement()
        .accessibilityLabel(summary)
    }

    @ViewBuilder
    private func column(_ level: Double, isNow: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: LitheDesign.xs / 2, style: .continuous)
        let color = isNow ? Color.accentColor : Color.primary.opacity(0.55)
        if level < 0 {
            Hatch()
                .stroke(isNow ? Color.accentColor : LitheDesign.hatch, lineWidth: 1)
                .background(LitheDesign.wash)
                .clipShape(shape)
        } else {
            shape.fill(color)
        }
    }

    private var axis: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                HStack {
                    Text(verbatim: "00")
                    Spacer()
                    Text(verbatim: "24")
                }
                Text(verbatim: "12").frame(maxWidth: .infinity)
                mark("sunrise", at: sunrise, width)
                mark("sunset", at: sunset, width)
            }
        }
        .font(LitheDesign.captionFont.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(height: LitheDesign.markSize)
    }

    /// The sun's own marks, where it really comes up and goes down. Left out
    /// when one would land on a number.
    @ViewBuilder
    private func mark(_ symbol: String, at minute: Double?, _ width: CGFloat) -> some View {
        if let minute {
            let x = width * minute / 1440
            let isClear = [0, width / 2, width].allSatisfy { abs($0 - x) > LitheDesign.iconColumn }
            if isClear {
                Image(systemName: symbol)
                    .frame(width: LitheDesign.iconColumn)
                    .offset(x: x - LitheDesign.iconColumn / 2)
            }
        }
    }

    /// Under zero the columns grow downwards in meaning but stay short and
    /// hatched: the darker, the shorter.
    static func share(of level: Double) -> CGFloat {
        if level < 0 {
            return 0.06 + 0.08 * (1 - min(level / BrightnessScale.lowest, 1))
        }
        return 0.16 + 0.84 * min(level, 100) / 100
    }
}
