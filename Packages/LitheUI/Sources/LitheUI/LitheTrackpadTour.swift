import SwiftUI

/// A small MacBook that shows what sliding along the edges of its trackpad
/// does: the display brightens, sound comes out, the keys light up, the picture
/// moves on.
///
/// Draws one moment. `LitheTrackpadTour` runs it.
public struct LitheTourScene: View {

    private let frame: EdgeTour.Frame?
    private let active: TrackpadEdge?
    private let map: EdgeMap
    private let symbols: [TrackpadEdge: String]
    private let indicator: LitheHUDContent?

    /// - Parameters:
    ///   - frame: the moment to draw; nil draws the Mac at rest.
    ///   - active: the edge to light when there is no frame, being slid along for real.
    ///   - indicator: what the little display says at this moment.
    public init(
        frame: EdgeTour.Frame?,
        active: TrackpadEdge? = nil,
        map: EdgeMap,
        symbols: [TrackpadEdge: String],
        indicator: LitheHUDContent? = nil
    ) {
        self.frame = frame
        self.active = active
        self.map = map
        self.symbols = symbols
        self.indicator = indicator
    }

    public var body: some View {
        VStack(spacing: LitheDesign.xs) {
            display
            base
        }
        .frame(maxWidth: .infinity)
        // A Mac is the same grey in light and dark.
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    /// How far the edge with this job has been slid just now.
    private func amount(_ jobs: EdgeJob...) -> Double {
        guard let frame, jobs.contains(map[frame.edge]) else { return 0 }
        return frame.amount
    }

    // MARK: The display

    private var display: some View {
        let light = amount(.brightness)
        // Another tab is another page: the sun jumps where skipping moves it.
        let tab = (amount(.tabs) * Double(TourTabs.count - 1)).rounded()
        return TourPicture(progress: amount(.seek, .track) + tab / Double(TourTabs.count - 1))
            .overlay(alignment: .top) {
                if let frame, map[frame.edge] == .tabs, frame.indicator > 0 {
                    TourTabs(selected: Int(tab)).opacity(frame.indicator)
                }
            }
            // At rest the backlight is turned down, which leaves somewhere to go.
            .overlay(Color.black.opacity(0.3 * (1 - light)))
            .overlay(alignment: .bottom) { miniature }
            .clipShape(RoundedRectangle(cornerRadius: LitheDesign.groupRadius, style: .continuous))
            .padding(LitheDesign.s)
            .background(Color(white: 0.05), in: RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            }
            .frame(width: LitheDesign.tourWidth, height: LitheDesign.tourDisplayHeight)
            // One shadow around the whole display, not one per layer.
            .compositingGroup()
            .shadow(color: Color.accentColor.opacity(0.55 * light), radius: LitheDesign.xl * light)
    }

    /// The real indicator, as small as the display it is on.
    @ViewBuilder
    private var miniature: some View {
        if let frame, let indicator, frame.indicator > 0 {
            let scale = 0.62
            LitheHUD(indicator)
                .background(Color(white: 0.16).opacity(0.94), in: RoundedRectangle(cornerRadius: LitheDesign.panelRadius, style: .continuous))
                .scaleEffect(scale)
                .frame(width: LitheDesign.hudWidth * scale, height: LitheDesign.hudHeight * scale)
                .padding(.bottom, LitheDesign.m)
                .opacity(frame.indicator)
        }
    }

    // MARK: The keyboard and the trackpad

    private var base: some View {
        VStack(spacing: LitheDesign.m) {
            TourKeyboard(light: amount(.keyboardLight))
                .frame(height: LitheDesign.tourKeyboardHeight)
            LitheTrackpad(
                symbols: symbols,
                active: frame.map { $0.isSliding ? $0.edge : nil } ?? active,
                finger: frame,
                summary: ""
            )
        }
        .padding(LitheDesign.m)
        .frame(width: LitheDesign.tourWidth)
        .background {
            RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.21), Color(white: 0.15)], startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: LitheDesign.cardRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                }
        }
        .overlay {
            HStack(spacing: LitheDesign.tourWidth) {
                TourSound(level: amount(.volume)).scaleEffect(x: -1)
                TourSound(level: amount(.volume))
            }
            .fixedSize()
        }
    }
}

/// `LitheTourScene` running: one edge after the other, with a line under it
/// that names the edge and what it does.
public struct LitheTrackpadTour: View {

    private let tour: EdgeTour
    private let map: EdgeMap
    private let symbols: [TrackpadEdge: String]
    private let caption: (TrackpadEdge) -> Text
    private let indicator: (EdgeTour.Frame) -> LitheHUDContent?

    @State private var start = Date()

    public init(
        tour: EdgeTour,
        map: EdgeMap,
        symbols: [TrackpadEdge: String],
        caption: @escaping (TrackpadEdge) -> Text,
        indicator: @escaping (EdgeTour.Frame) -> LitheHUDContent?
    ) {
        self.tour = tour
        self.map = map
        self.symbols = symbols
        self.caption = caption
        self.indicator = indicator
    }

    public var body: some View {
        if LitheDesign.motion == nil {
            TimelineView(.periodic(from: start, by: EdgeTour.perEdge)) { context in
                // Past the boundary, not on it: the clock may be a hair early.
                picture(tour.still(at: context.date.timeIntervalSince(start) + EdgeTour.perEdge / 2))
            }
        } else {
            TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                picture(tour.frame(at: context.date.timeIntervalSince(start)))
            }
        }
    }

    private func picture(_ frame: EdgeTour.Frame?) -> some View {
        VStack(spacing: LitheDesign.m) {
            LitheTourScene(frame: frame, map: map, symbols: symbols, indicator: frame.flatMap(indicator))
            LitheTourCaption(frame.map { caption($0.edge) })
        }
    }
}

/// The line under the picture. Keeps its height with nothing to say.
public struct LitheTourCaption: View {

    private let text: Text?

    public init(_ text: Text?) { self.text = text }

    public var body: some View {
        (text ?? Text(verbatim: " "))
            .font(LitheDesign.titleFont)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Drawing

/// What is on the little display: a sun over hills. Skipping ahead moves the
/// sun. All of it in the accent, so it belongs to whatever colour the Mac is
/// set to.
private struct TourPicture: View, Animatable {

    var progress: Double

    var body: some View {
        Canvas { context, size in
            let all = Path(CGRect(origin: .zero, size: size))
            context.fill(all, with: .color(.white))
            context.fill(all, with: .linearGradient(
                Gradient(colors: [.accentColor, .accentColor.opacity(0.35)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.8)
            ))

            let across = 0.26 + 0.5 * progress
            let sun = CGPoint(x: size.width * across, y: size.height * (0.24 + 1.1 * pow(across - 0.5, 2)))
            for (radius, opacity) in [(0.34, 0.14), (0.23, 0.2), (0.13, 1.0)] {
                let side = size.height * radius
                context.fill(
                    Path(ellipseIn: CGRect(x: sun.x - side, y: sun.y - side, width: side * 2, height: side * 2)),
                    with: .color(.white.opacity(opacity))
                )
            }

            for (base, height, waves, phase, shade) in [
                (0.62, 0.10, 1.3, 0.4, 0.22), (0.74, 0.09, 1.9, 2.3, 0.42), (0.88, 0.06, 1.5, 4.4, 0.62),
            ] {
                var hill = Path()
                hill.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...60 {
                    let x = Double(step) / 60
                    let y = base - height * sin(x * waves * 2 * .pi + phase)
                    hill.addLine(to: CGPoint(x: size.width * x, y: size.height * y))
                }
                hill.addLine(to: CGPoint(x: size.width, y: size.height))
                hill.closeSubpath()
                context.fill(hill, with: .color(.accentColor))
                context.fill(hill, with: .color(.black.opacity(shade)))
            }
        }
    }
}

/// A browser's row of tabs along the top of the little display.
private struct TourTabs: View {

    static let count = 5

    let selected: Int

    var body: some View {
        HStack(spacing: LitheDesign.xs) {
            ForEach(0..<Self.count, id: \.self) { index in
                Capsule()
                    .fill(index == selected ? Color.white : Color.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(index == selected ? Color.accentColor : Color.white.opacity(0.5))
                            .frame(width: LitheDesign.xl, height: LitheDesign.xs)
                            .padding(.leading, LitheDesign.s)
                    }
            }
        }
        .frame(height: LitheDesign.l)
        .padding(LitheDesign.s)
        .background(Color(white: 0.16).opacity(0.94))
    }
}

/// Four rows of keys. The light comes out around them, as it does.
private struct TourKeyboard: View {

    let light: Double

    var body: some View {
        Canvas { context, size in
            let gap = 3.0, rows = 4, columns = 14
            let key = CGSize(
                width: (size.width - gap * Double(columns + 1)) / Double(columns),
                height: (size.height - gap * Double(rows + 1)) / Double(rows)
            )
            let well = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6)
            context.fill(well, with: .color(Color(white: 0.09)))
            context.fill(well, with: .color(.white.opacity(0.85 * light)))

            for row in 0..<rows {
                var column = 0
                while column < columns {
                    // The space bar, in the middle of the last row.
                    let span = row == rows - 1 && column == 4 ? 6 : 1
                    let rect = CGRect(
                        x: gap + Double(column) * (key.width + gap),
                        y: gap + Double(row) * (key.height + gap),
                        width: key.width * Double(span) + gap * Double(span - 1),
                        height: key.height
                    )
                    context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Color(white: 0.17)))
                    if span == 1 {
                        let mark = CGRect(x: rect.midX - 2, y: rect.midY - 1.5, width: 4, height: 3)
                        context.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(.white.opacity(0.28 + 0.72 * light)))
                    }
                    column += span
                }
            }
        }
        .shadow(color: .white.opacity(0.6 * light), radius: LitheDesign.s * light)
    }
}

/// Sound leaving the right side of the Mac: more arcs, the louder it is.
private struct TourSound: View {

    let level: Double

    var body: some View {
        Canvas { context, size in
            for ring in 0..<3 {
                let heard = min(max(level * 3.2 - Double(ring), 0), 1)
                guard heard > 0 else { continue }
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: -size.width * 0.35, y: size.height / 2),
                    radius: size.width * (0.55 + 0.27 * Double(ring)),
                    startAngle: .degrees(-38), endAngle: .degrees(38), clockwise: false
                )
                context.stroke(
                    arc,
                    with: .color(.accentColor.opacity(heard * (0.95 - 0.25 * Double(ring)))),
                    style: StrokeStyle(lineWidth: 4, lineCap: .round)
                )
            }
        }
        .frame(width: LitheDesign.tourSoundWidth, height: LitheDesign.trackpadHeight)
    }
}
