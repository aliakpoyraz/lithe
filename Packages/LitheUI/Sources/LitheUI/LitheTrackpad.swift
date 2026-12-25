import SwiftUI

/// The trackpad seen from above, with what each edge does on it. The edge a
/// finger is sliding along fills with the accent.
public struct LitheTrackpad: View {

    private let symbols: [TrackpadEdge: String]
    private let active: TrackpadEdge?
    private let finger: EdgeTour.Frame?
    private let summary: String

    /// - Parameters:
    ///   - symbols: a mark for every edge that has a job; the others stay blank.
    ///   - finger: a fingertip to draw, where it is shown how to slide.
    ///   - summary: what the picture says, for VoiceOver.
    public init(
        symbols: [TrackpadEdge: String],
        active: TrackpadEdge?,
        finger: EdgeTour.Frame? = nil,
        summary: String
    ) {
        self.symbols = symbols
        self.active = active
        self.finger = finger
        self.summary = summary
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
            .fill(LitheDesign.wash)
            .overlay {
                RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            }
            .overlay(alignment: .top) { strip(.top) }
            .overlay(alignment: .bottom) { strip(.bottom) }
            .overlay(alignment: .leading) { strip(.left) }
            .overlay(alignment: .trailing) { strip(.right) }
            .overlay { if let finger, finger.touch > 0 { fingertip(finger) } }
            .aspectRatio(1.6, contentMode: .fit)
            .frame(height: LitheDesign.trackpadHeight)
            .animation(LitheDesign.motion, value: active)
            .accessibilityElement()
            .accessibilityLabel(summary)
    }

    /// Rightwards and upwards is more, as on the real one.
    private func fingertip(_ finger: EdgeTour.Frame) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            let inset = LitheDesign.xs + LitheDesign.iconColumn / 2
            let along = 0.24 + 0.52 * finger.amount
            let place = switch finger.edge {
            case .top: CGPoint(x: size.width * along, y: inset)
            case .bottom: CGPoint(x: size.width * along, y: size.height - inset)
            case .left: CGPoint(x: inset, y: size.height * (1 - along))
            case .right: CGPoint(x: size.width - inset, y: size.height * (1 - along))
            }
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.7 * finger.tick), lineWidth: 2)
                    .scaleEffect(1 + 0.55 * finger.tick)
                Circle()
                    .fill(Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.45), radius: LitheDesign.xs, y: 2)
            }
            .frame(width: LitheDesign.roundButtonSize, height: LitheDesign.roundButtonSize)
            // Coming down onto the glass, not appearing on it.
            .scaleEffect(1.5 - 0.5 * finger.touch)
            .opacity(finger.touch)
            .position(place)
        }
    }

    private func strip(_ edge: TrackpadEdge) -> some View {
        let symbol = symbols[edge]
        let isActive = edge == active
        let long = edge.isHorizontal ? LitheDesign.trackpadHeight : LitheDesign.trackpadHeight * 0.55
        return Capsule()
            .fill(isActive ? Color.accentColor : Color.accentColor.opacity(symbol == nil ? 0 : 0.16))
            .overlay {
                if let symbol {
                    Image(systemName: symbol)
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(isActive ? Color.white : Color.accentColor)
                }
            }
            .frame(
                width: edge.isHorizontal ? long : LitheDesign.iconColumn,
                height: edge.isHorizontal ? LitheDesign.iconColumn : long
            )
            .padding(LitheDesign.xs)
    }
}
