import SwiftUI

// MARK: - Slider

/// Lithe's slider, in two looks over the same behaviour.
///
/// `.track` is the window's: a thin track with a capsule knob, the icon and
/// the read-out beside it. `.capsule` is the panel's: the whole capsule is the
/// track, filled from the left, with the icon and the value inside it — a
/// target big enough to hit on the way past.
///
/// `zero` marks where a second, different kind of range begins below the first —
/// brightness uses it for the stretch where the backlight has run out and the
/// picture is darkened instead. That stretch is drawn hatched so the change of
/// meaning is visible before the value gets there, and the value catches
/// briefly at the boundary.
///
/// `ceiling` is the same thing mirrored at the top: where a range beyond the
/// ordinary one starts — brightness uses it for the stretch where the picture is
/// lifted past SDR white on a display with HDR headroom.
public struct LitheSlider: View {

    public enum Style: Sendable {
        case track, capsule
    }

    /// Something that opens under a capsule slider, the way Control Center's
    /// sound slider opens to its details. A click on the capsule opens or
    /// closes it, a drag still sets the value, and an arrow at the right end
    /// says which way it is.
    public struct Disclosure {
        public let isOpen: Bool
        /// What a click does, for VoiceOver: "Show app volumes".
        public let label: String
        public let toggle: () -> Void

        public init(isOpen: Bool, label: String, toggle: @escaping () -> Void) {
            self.isOpen = isOpen
            self.label = label
            self.toggle = toggle
        }
    }

    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let zero: Double?
    private let ceiling: Double?
    private let symbol: String?
    private let label: String
    private let valueText: String
    private let isEnabled: Bool
    private let style: Style
    private let showsValue: Bool
    private let disclosure: Disclosure?

    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragging = false

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        zero: Double? = nil,
        ceiling: Double? = nil,
        symbol: String?,
        label: String,
        valueText: String,
        isEnabled: Bool = true,
        style: Style = .track,
        showsValue: Bool = true,
        disclosure: Disclosure? = nil
    ) {
        self._value = value
        self.range = range
        self.zero = zero
        self.ceiling = ceiling
        self.symbol = symbol
        self.label = label
        self.valueText = valueText
        self.isEnabled = isEnabled
        self.style = style
        self.showsValue = showsValue
        self.disclosure = disclosure
    }

    public var body: some View {
        Group {
            switch style {
            case .track: trackRow
            case .capsule: capsule
            }
        }
        .opacity(isEnabled ? 1 : 0.4)
        // A level nobody can set may still have something to open under it.
        .allowsHitTesting(isEnabled || disclosure != nil)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            let step = (range.upperBound - range.lowerBound) / 20
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
            @unknown default: break
            }
        }
        .modifier(DisclosureAction(disclosure: disclosure))
    }

    // MARK: Track

    private var trackRow: some View {
        HStack(spacing: LitheDesign.m) {
            if let symbol {
                Image(systemName: symbol)
                    .font(LitheDesign.symbolFont)
                    .foregroundStyle(.secondary)
                    .frame(width: LitheDesign.iconColumn)
                    .accessibilityHidden(true)
            }
            track
            if showsValue {
                Text(valueText)
                    .font(LitheDesign.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: LitheDesign.valueColumn, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }

    private var track: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let knob = LitheDesign.knobWidth
            let travel = max(width - knob, 1)
            let position = knob / 2 + travel * fraction(of: value)
            let boundary = zeroFraction.map { knob / 2 + travel * $0 }
            let top = ceilingFraction.map { knob / 2 + travel * $0 }
            let thickness = hasZones ? LitheDesign.zoneTrackHeight : LitheDesign.trackHeight

            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    LitheDesign.wash
                    Rectangle()
                        .fill(isBelow ? AnyShapeStyle(Color.secondary.opacity(0.5)) : AnyShapeStyle(Color.accentColor))
                        .frame(width: position)
                    if let boundary {
                        Hatch()
                            .stroke(LitheDesign.hatch, lineWidth: 1)
                            .frame(width: boundary)
                    }
                    if let top {
                        boostZone
                            .frame(width: max(width - top, 0))
                            .offset(x: top)
                    }
                }
                .frame(width: width, height: thickness, alignment: .leading)
                .clipShape(Capsule())

                if let boundary { tick(at: boundary, height: thickness + LitheDesign.s) }
                if let top { tick(at: top, height: thickness + LitheDesign.s) }

                Capsule()
                    .fill(.white)
                    .overlay(Capsule().strokeBorder(.black.opacity(0.1), lineWidth: LitheDesign.hairline))
                    .shadow(color: .black.opacity(0.22), radius: LitheDesign.xs / 2, y: 1)
                    .frame(width: knob, height: LitheDesign.knobHeight)
                    .scaleEffect(isDragging ? 1.12 : 1)
                    .offset(x: position - knob / 2)
                    .animation(LitheDesign.spring, value: isDragging)
            }
            .frame(width: width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        set(atFraction: (drag.location.x - knob / 2) / travel)
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(height: LitheDesign.sliderHeight)
    }

    // MARK: Capsule

    private var capsule: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let height = LitheDesign.capsuleHeight
            let bar = max(height, width * fraction(of: value))
            let arrow = disclosure == nil ? 0 : LitheDesign.iconColumn + LitheDesign.xs
            let valueOnBar = bar > width - LitheDesign.valueColumn - LitheDesign.l - arrow
            let arrowOnBar = bar > width - LitheDesign.l - LitheDesign.xs

            ZStack(alignment: .leading) {
                LitheDesign.wash
                if let zeroFraction {
                    Hatch()
                        .stroke(LitheDesign.hatch, lineWidth: 1)
                        .frame(width: width * zeroFraction)
                }
                if let ceilingFraction {
                    boostZone
                        .frame(width: width * (1 - ceilingFraction))
                        .offset(x: width * ceilingFraction)
                }
                Capsule()
                    .fill(isBelow ? barDimmed : barFill)
                    .shadow(color: .black.opacity(0.14), radius: LitheDesign.xs, y: 1)
                    .frame(width: bar)
                if let zeroFraction { tick(at: width * zeroFraction, height: height * 0.45) }
                if let ceilingFraction { tick(at: width * ceilingFraction, height: height * 0.45) }

                HStack(spacing: LitheDesign.s) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(LitheDesign.bubbleSymbolFont)
                            .foregroundStyle(Self.ink)
                            .frame(width: LitheDesign.xl)
                    }
                    Spacer(minLength: 0)
                    if showsValue {
                        Text(valueText)
                            .font(LitheDesign.smallFont.weight(.semibold).monospacedDigit())
                            .foregroundStyle(valueOnBar ? Self.ink : Color.primary)
                    }
                    if let disclosure {
                        Image(systemName: "chevron.right")
                            .font(LitheDesign.symbolFont.weight(.semibold))
                            .foregroundStyle(arrowOnBar ? Self.ink : Color.secondary)
                            .rotationEffect(.degrees(disclosure.isOpen ? 90 : 0))
                            .animation(LitheDesign.spring, value: disclosure.isOpen)
                            .frame(width: LitheDesign.iconColumn)
                    }
                }
                .padding(.leading, LitheDesign.s)
                .padding(.trailing, disclosure == nil ? LitheDesign.l : LitheDesign.m)
                .accessibilityHidden(true)
            }
            .frame(width: width, height: height)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        // With something to open, a press waits to see whether
                        // it becomes a drag: a click opens, a drag sets.
                        if disclosure != nil && !isDragging {
                            guard isEnabled, abs(drag.translation.width) > LitheDesign.xs else { return }
                            isDragging = true
                        }
                        set(atFraction: drag.location.x / width)
                    }
                    .onEnded { _ in
                        if let disclosure, !isDragging { disclosure.toggle() }
                        isDragging = false
                    }
            )
        }
        .frame(height: LitheDesign.capsuleHeight)
    }

    // MARK: Parts

    /// Text on the white fill keeps one dark colour in both appearances: the
    /// fill itself does not change with the theme.
    private static let ink = Color.black.opacity(0.78)

    private var barFill: Color {
        colorScheme == .dark ? .white.opacity(0.88) : .white
    }

    private var barDimmed: Color {
        .white.opacity(colorScheme == .dark ? 0.32 : 0.5)
    }

    /// The stretch above 100: warmer towards the end, because that is where
    /// the display spends its HDR headroom.
    private var boostZone: some View {
        LinearGradient(
            colors: [LitheTone.warn.color.opacity(0.08), LitheTone.warn.color.opacity(0.7)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func tick(at x: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(Color.primary.opacity(0.45))
            .frame(width: LitheDesign.xs / 2, height: height)
            .offset(x: x - LitheDesign.xs / 4)
    }

    private var hasZones: Bool { zeroFraction != nil || ceilingFraction != nil }

    private var isBelow: Bool { zero.map { value < $0 } ?? false }

    private func set(atFraction raw: Double) {
        let span = range.upperBound - range.lowerBound
        value = snapped(range.lowerBound + min(max(raw, 0), 1) * span)
    }

    private func fraction(of value: Double) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    private var zeroFraction: Double? {
        guard let zero, zero > range.lowerBound else { return nil }
        return fraction(of: zero)
    }

    private var ceilingFraction: Double? {
        guard let ceiling, ceiling < range.upperBound else { return nil }
        return fraction(of: ceiling)
    }

    /// Whole numbers only, and a small catch at the boundary so "exactly the
    /// lowest backlight" is easy to land on from either side — and the same at
    /// the ceiling for "full backlight, nothing lifted".
    private func snapped(_ raw: Double) -> Double {
        let rounded = raw.rounded()
        if let zero, zero > range.lowerBound, abs(rounded - zero) <= 2 { return zero }
        if let ceiling, ceiling < range.upperBound, abs(rounded - ceiling) <= 2 { return ceiling }
        return rounded
    }
}

/// A slider that opens something offers it to VoiceOver as a named action;
/// one that does not gets no action at all, not an empty one.
private struct DisclosureAction: ViewModifier {
    let disclosure: LitheSlider.Disclosure?

    func body(content: Content) -> some View {
        if let disclosure {
            content.accessibilityAction(named: disclosure.label) { disclosure.toggle() }
        } else {
            content
        }
    }
}

/// Diagonal lines across whatever rectangle it is given.
struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let gap = LitheDesign.hatchGap
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += gap
        }
        return path
    }
}

// MARK: - Quick toggle

/// A glass bubble with its name underneath: the things that get flicked on the
/// way past. Tinted means on.
///
/// A toggle with more than two states takes a `menu`. The click still just turns
/// the thing on or off — it never cycles through modes blind — and the modes
/// are a right-click away.
public struct LitheQuickToggle<MenuContent: View>: View {

    private let title: String
    private let symbol: String
    private let isOn: Bool
    private let tone: LitheTone
    private let help: String
    private let action: () -> Void
    private let menu: MenuContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        _ title: String,
        symbol: String,
        isOn: Bool,
        tone: LitheTone = .accent,
        help: String = "",
        action: @escaping () -> Void,
        @ViewBuilder menu: () -> MenuContent
    ) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.tone = tone
        self.help = help
        self.action = action
        self.menu = menu()
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: LitheDesign.xs) {
                LitheBubbleFace(symbol: symbol, isOn: isOn, tone: tone)
                Text(title)
                    .font(LitheDesign.captionFont.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : LitheDesign.motion, value: isOn)
        .contextMenu { menu }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityValue(help)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

extension LitheQuickToggle where MenuContent == EmptyView {
    public init(
        _ title: String,
        symbol: String,
        isOn: Bool,
        tone: LitheTone = .accent,
        help: String = "",
        action: @escaping () -> Void
    ) {
        self.init(title, symbol: symbol, isOn: isOn, tone: tone, help: help, action: action) { EmptyView() }
    }
}

/// The round glass face of a quick switch, on its own so the panel's editor
/// can draw the same bubble without the button behind it.
public struct LitheBubbleFace: View {

    private let symbol: String
    private let isOn: Bool
    private let tone: LitheTone

    public init(symbol: String, isOn: Bool, tone: LitheTone = .accent) {
        self.symbol = symbol
        self.isOn = isOn
        self.tone = tone
    }

    public var body: some View {
        Image(systemName: symbol)
            .font(LitheDesign.bubbleSymbolFont)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .frame(width: LitheDesign.bubbleSize, height: LitheDesign.bubbleSize)
            .litheGlass(Circle(), role: isOn ? .tinted(tone.color) : .control, interactive: true)
    }
}

// MARK: - Buttons

/// A round glass button with an icon, or a capsule when it has a title too.
public struct LitheRoundButton: View {

    private let icon: Image
    private let title: String?
    private let trailing: String?
    private let help: String
    private let action: () -> Void

    public init(systemName: String, title: String? = nil, trailing: String? = nil, help: String, action: @escaping () -> Void) {
        self.init(image: Image(systemName: systemName), title: title, trailing: trailing, help: help, action: action)
    }

    /// For a mark that is not a symbol, such as another service's logo; give
    /// it as a template image so it takes the text colour.
    public init(image: Image, title: String? = nil, trailing: String? = nil, help: String, action: @escaping () -> Void) {
        self.icon = image
        self.title = title
        self.trailing = trailing
        self.help = help
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: LitheDesign.xs) {
                icon
                    .resizable()
                    .scaledToFit()
                    .font(LitheDesign.symbolFont)
                    .frame(width: LitheDesign.symbolSize, height: LitheDesign.symbolSize)
                if let title {
                    Text(title)
                        .font(LitheDesign.smallFont)
                }
                if let trailing {
                    Text(trailing)
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, title == nil ? 0 : LitheDesign.m)
            .frame(minWidth: LitheDesign.roundButtonSize, minHeight: LitheDesign.roundButtonSize)
            .litheGlass(Capsule(), role: .control, interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title ?? help)
    }
}

/// A small borderless button that is only an icon, with a visible hover.
public struct LitheIconButton: View {

    private let systemName: String
    private let help: String
    private let action: () -> Void

    @State private var hovering = false

    public init(systemName: String, help: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.help = help
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(LitheDesign.symbolFont)
                .foregroundStyle(.secondary)
                .frame(width: LitheDesign.chipHeight, height: LitheDesign.chipHeight)
                .background(Color.primary.opacity(hovering ? 0.09 : 0.001), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

extension View {
    /// A chip: a small glass capsule around a short label or a menu. Tinted
    /// means it is the one in use, as with the round switches.
    public func litheChip(isOn: Bool = false) -> some View {
        font(LitheDesign.smallFont)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .padding(.horizontal, isOn ? LitheDesign.m : LitheDesign.s)
            .frame(minHeight: LitheDesign.chipHeight)
            .litheGlass(Capsule(), role: isOn ? .tinted(LitheTone.accent.color) : .control, interactive: true)
    }

    /// A picker drawn as a pop-up button sized to its value.
    public func litheMenuPicker() -> some View {
        pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
    }
}

// MARK: - Capsule segment

/// Two to four choices in a capsule, with a glass lens that slides to the one
/// picked. `.large` is the window's display chooser; `.regular` the panel's
/// and the window's smaller choices.
public struct LitheCapsulePicker<Value: Hashable>: View {

    public struct Option: Identifiable {
        public let value: Value
        public let title: String
        public let symbol: String?
        public var id: Value { value }

        public init(_ value: Value, title: String, symbol: String? = nil) {
            self.value = value
            self.title = title
            self.symbol = symbol
        }
    }

    public enum Size: Sendable {
        case regular, large
    }

    @Binding private var selection: Value?
    private let options: [Option]
    private let size: Size
    private let fills: Bool
    private let deselectable: Bool

    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(selection: Binding<Value>, options: [Option], size: Size = .regular, fills: Bool = true) {
        self._selection = Binding(
            get: { selection.wrappedValue },
            set: { if let value = $0 { selection.wrappedValue = value } }
        )
        self.options = options
        self.size = size
        self.fills = fills
        self.deselectable = false
    }

    /// A segment that can also have nothing picked: a click on the picked
    /// option lets it go, and the lens goes with it. For things that open
    /// under the segment and close again.
    public init(optional selection: Binding<Value?>, options: [Option], size: Size = .regular, fills: Bool = true) {
        self._selection = selection
        self.options = options
        self.size = size
        self.fills = fills
        self.deselectable = true
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                segment(option)
            }
        }
        .padding(LitheDesign.segmentInset)
        .frame(height: size == .large ? LitheDesign.selectorHeight : LitheDesign.segmentHeight)
        .background(LitheDesign.wash, in: Capsule())
        .fixedSize(horizontal: !fills, vertical: false)
    }

    private func segment(_ option: Option) -> some View {
        let selected = option.value == selection
        return Button {
            withAnimation(reduceMotion ? nil : LitheDesign.spring) {
                selection = selected && deselectable ? nil : option.value
            }
        } label: {
            HStack(spacing: LitheDesign.s) {
                if let symbol = option.symbol {
                    Image(systemName: symbol)
                        .font(LitheDesign.symbolFont)
                }
                Text(option.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(size == .large ? LitheDesign.bodyFont : LitheDesign.smallFont)
            .fontWeight(selected ? .semibold : .regular)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, size == .large ? LitheDesign.l : LitheDesign.m)
            .frame(maxWidth: fills ? .infinity : nil, maxHeight: .infinity)
            .background {
                if selected {
                    Color.clear
                        .litheGlass(Capsule(), role: .lens, interactive: true)
                        .matchedGeometryEffect(id: "lens", in: lens)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Rows

/// The line between two rows of a group.
public struct LitheDivider: View {
    public init() {}
    public var body: some View {
        Divider().padding(.leading, LitheDesign.m)
    }
}

/// One setting: its name, an optional line saying what it is worth, an
/// optional explanation underneath, and the control that changes it.
public struct LitheSettingRow<Accessory: View, Control: View>: View {

    private let title: String
    private let detail: String?
    private let hint: String?
    private let help: String
    private let accessory: Accessory
    private let control: Control

    public init(
        _ title: String,
        detail: String? = nil,
        hint: String? = nil,
        help: String = "",
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder control: () -> Control
    ) {
        self.title = title
        self.detail = detail
        self.hint = hint
        self.help = help
        self.accessory = accessory()
        self.control = control()
    }

    public var body: some View {
        HStack(spacing: LitheDesign.m) {
            VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                HStack(spacing: LitheDesign.s) {
                    Text(title)
                        .font(LitheDesign.bodyFont)
                    accessory
                }
                if let detail {
                    Text(detail)
                        .font(LitheDesign.smallFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let hint {
                    Text(hint)
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: LitheDesign.s)
            control
        }
        .padding(.vertical, LitheDesign.xs)
        .frame(minHeight: LitheDesign.rowHeight)
        .help(help)
        // Named as a group, so a menu or a stepper with no words of its own is
        // read out as part of the setting it belongs to.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension LitheSettingRow where Accessory == EmptyView {
    public init(
        _ title: String,
        detail: String? = nil,
        hint: String? = nil,
        help: String = "",
        @ViewBuilder control: () -> Control
    ) {
        self.init(title, detail: detail, hint: hint, help: help, accessory: { EmptyView() }, control: control)
    }
}

/// An on/off setting: a row with a switch.
public struct LitheToggleRow: View {

    private let title: String
    private let detail: String?
    private let hint: String?
    private let help: String
    private let isOn: Binding<Bool>
    private let isEnabled: Bool

    public init(
        _ title: String,
        detail: String? = nil,
        hint: String? = nil,
        help: String = "",
        isOn: Binding<Bool>,
        isEnabled: Bool = true
    ) {
        self.title = title
        self.detail = detail
        self.hint = hint
        self.help = help
        self.isOn = isOn
        self.isEnabled = isEnabled
    }

    public var body: some View {
        LitheSettingRow(title, detail: detail, hint: hint, help: help) {
            LitheSwitch(isOn, label: title, isEnabled: isEnabled)
        }
        .opacity(isEnabled ? 1 : 0.55)
    }
}

/// A switch with no visible label of its own. Its size follows the surrounding
/// `controlSize`: regular in the window, small in the panel.
public struct LitheSwitch: View {
    private let isOn: Binding<Bool>
    private let label: String
    private let isEnabled: Bool

    /// - Parameter label: what it switches, for VoiceOver.
    public init(_ isOn: Binding<Bool>, label: String, isEnabled: Bool = true) {
        self.isOn = isOn
        self.label = label
        self.isEnabled = isEnabled
    }

    public var body: some View {
        Toggle(label, isOn: isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .disabled(!isEnabled)
    }
}

/// Minus, the value, plus: for a value picked from a short ordered list.
public struct LitheStepper: View {

    private let valueText: String
    private let canDecrement: Bool
    private let canIncrement: Bool
    private let decrement: () -> Void
    private let increment: () -> Void

    public init(
        _ valueText: String,
        canDecrement: Bool,
        canIncrement: Bool,
        decrement: @escaping () -> Void,
        increment: @escaping () -> Void
    ) {
        self.valueText = valueText
        self.canDecrement = canDecrement
        self.canIncrement = canIncrement
        self.decrement = decrement
        self.increment = increment
    }

    public var body: some View {
        HStack(spacing: LitheDesign.xs / 2) {
            step("minus", enabled: canDecrement, action: decrement)
            Text(valueText)
                .font(LitheDesign.bodyFont.monospacedDigit())
                .frame(minWidth: LitheDesign.stepperValueWidth)
            step("plus", enabled: canIncrement, action: increment)
        }
        .padding(.horizontal, LitheDesign.xs / 2)
        .frame(height: LitheDesign.chipHeight + LitheDesign.xs / 2)
        .background(LitheDesign.wash, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if canIncrement { increment() }
            case .decrement: if canDecrement { decrement() }
            @unknown default: break
            }
        }
    }

    private func step(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(LitheDesign.symbolFont)
                .frame(width: LitheDesign.chipHeight, height: LitheDesign.chipHeight - LitheDesign.xs / 2)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}

// MARK: - Badge

/// A short word that qualifies the thing next to it, in the tone of what it
/// means.
public struct LitheBadge: View {

    private let text: String
    private let symbol: String?
    private let tone: LitheTone

    public init(_ text: String, symbol: String? = nil, tone: LitheTone = .neutral) {
        self.text = text
        self.symbol = symbol
        self.tone = tone
    }

    public var body: some View {
        HStack(spacing: LitheDesign.xs / 2) {
            if let symbol {
                Image(systemName: symbol)
                    .font(LitheDesign.markFont)
            }
            Text(text)
                .font(LitheDesign.captionFont.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tone.color)
        .padding(.horizontal, LitheDesign.s)
        .frame(minHeight: LitheDesign.markSize)
        .background(tone.color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// A row that goes somewhere: a subject on the left, what it is worth right now
/// on the right, and a chevron.
public struct LitheNavRow: View {

    private let title: String
    private let value: String
    private let action: () -> Void

    @State private var hovering = false

    public init(_ title: String, value: String, action: @escaping () -> Void) {
        self.title = title
        self.value = value
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: LitheDesign.s) {
                Text(title)
                    .font(LitheDesign.headingFont)
                Spacer(minLength: LitheDesign.s)
                Text(value)
                    .font(LitheDesign.captionFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.right")
                    .font(LitheDesign.markFont)
                    .foregroundStyle(.tertiary)
            }
            .litheRowPadding()
            .background(Color.primary.opacity(hovering ? 0.05 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
