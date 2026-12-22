import SwiftUI
import LitheUI

/// The brightness schedule, under the slider it moves: one switch until it is
/// on, then the day as a picture and the moments that shape it.
struct ScheduleRows: View {

    let screen: ScreenInfo

    private let service = ScheduleService.shared
    private let brightness = BrightnessService.shared

    private static let mostRules = 8

    var body: some View {
        LitheToggleRow(
            L10n.t("schedule.follow"),
            isOn: Binding(get: { service.follows(screen) }, set: { service.setFollows($0, screen) }),
            isEnabled: !screen.isMirrored
        )
        if service.follows(screen) {
            if let until = service.quietUntil(screen) {
                LitheSettingRow(L10n.t("schedule.quiet"), detail: L10n.t(Calendar.current.isDateInToday(until) ? "schedule.quiet.today" : "schedule.quiet.until", clock(until))) {
                    Button(L10n.t("schedule.resume")) { service.resume(screen) }
                        .litheButtonStyle()
                        .fixedSize()
                }
            }
            // The sun moves by minutes a day and the marked hour once an hour.
            TimelineView(.everyMinute) { context in
                day(context.date)
            }
        }
    }

    private func day(_ now: Date) -> some View {
        let schedule = service.schedule
        let sun = schedule.sunMinutes(on: now)
        let changes = schedule.changes(sun: sun)
        return VStack(alignment: .leading, spacing: LitheDesign.s) {
            if !changes.isEmpty {
                LitheDayChart(
                    hours: BrightnessSchedule.hours(of: changes).map(shown),
                    now: Calendar.current.component(.hour, from: now),
                    sunrise: sun?.sunrise,
                    sunset: sun?.sunset,
                    summary: changes.map { "\(clock($0.minute)) \(label($0.level))" }.joined(separator: ", ")
                )
            }
            ForEach(schedule.rules) { rule in
                row(rule, sun: sun)
            }
            HStack {
                Button(L10n.t("schedule.add"), systemImage: "plus", action: add)
                    .buttonStyle(.borderless)
                    .font(LitheDesign.smallFont)
                    .disabled(schedule.rules.count >= Self.mostRules)
                Spacer(minLength: 0)
            }
            if schedule.rules.contains(where: { $0.moment == .sunrise || $0.moment == .sunset }) {
                LitheSettingRow(L10n.t("schedule.place"), detail: sunLine(sun)) {
                    Picker(L10n.t("schedule.place"), selection: Binding(
                        get: { schedule.sunPlace.id },
                        set: { service.schedule.place = $0 }
                    )) {
                        ForEach(SunPlace.all) { Text(verbatim: $0.id).tag($0.id) }
                    }
                    .litheMenuPicker()
                }
            }
            Text(L10n.t("schedule.help")).litheFootnote()
            // Both would be moving the same backlight.
            if screen.isBuiltIn {
                Text(L10n.t("schedule.auto")).litheFootnote()
            }
        }
        .padding(.vertical, LitheDesign.s)
    }

    // MARK: A rule

    /// One line where the card is wide enough, the level under the moment
    /// where it is not.
    private func row(_ rule: BrightnessSchedule.Rule, sun: (sunrise: Double, sunset: Double)?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: LitheDesign.s) {
                moment(rule, sun: sun)
                Spacer(minLength: LitheDesign.s)
                level(rule)
                toggle(rule)
            }
            VStack(spacing: LitheDesign.xs) {
                HStack(spacing: LitheDesign.s) {
                    moment(rule, sun: sun)
                    Spacer(minLength: LitheDesign.s)
                    toggle(rule)
                }
                HStack {
                    Spacer(minLength: 0)
                    level(rule)
                }
            }
        }
        .contextMenu { remove(rule) }
    }

    private func moment(_ rule: BrightnessSchedule.Rule, sun: (sunrise: Double, sunset: Double)?) -> some View {
        HStack(spacing: LitheDesign.s) {
            Menu {
                Button(L10n.t("schedule.sunrise"), systemImage: "sunrise") { change(rule) { $0.moment = .sunrise } }
                Button(L10n.t("schedule.sunset"), systemImage: "sunset") { change(rule) { $0.moment = .sunset } }
                Button(L10n.t("schedule.time"), systemImage: "clock") { change(rule) { $0.moment = .time(minute(of: rule, sun)) } }
                Divider()
                remove(rule)
            } label: {
                Text(name(rule.moment))
            }
            .fixedSize()

            switch rule.moment {
            case .time(let minute):
                DatePicker(name(rule.moment), selection: time(rule, minute), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .fixedSize()
            case .sunrise, .sunset:
                Text(sun == nil ? "" : clock(Double(minute(of: rule, sun))))
                    .font(LitheDesign.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .opacity(rule.isOn ? 1 : 0.55)
    }

    private func level(_ rule: BrightnessSchedule.Rule) -> some View {
        let value = shown(rule.level)
        return LitheStepper(
            label(rule.level),
            canDecrement: value > lowest,
            canIncrement: value < 100,
            decrement: { change(rule) { $0.level = max(value - Self.step, lowest) } },
            increment: { change(rule) { $0.level = min(value + Self.step, 100) } }
        )
        .fixedSize()
        .opacity(rule.isOn ? 1 : 0.55)
    }

    private func toggle(_ rule: BrightnessSchedule.Rule) -> some View {
        LitheSwitch(
            Binding(get: { rule.isOn }, set: { on in change(rule) { $0.isOn = on } }),
            label: name(rule.moment)
        )
        .controlSize(.small)
        .fixedSize()
    }

    private func remove(_ rule: BrightnessSchedule.Rule) -> some View {
        Button(L10n.t("schedule.remove"), systemImage: "trash", role: .destructive) {
            service.schedule.rules.removeAll { $0.id == rule.id }
        }
    }

    // MARK: Changing

    private static let step = 5.0

    /// Where the picture may not be darkened the schedule stops at zero too.
    private var lowest: Double { brightness.allowsBelowZero ? BrightnessService.lowest : 0 }

    private func shown(_ level: Double) -> Double { max(level, lowest) }

    private func change(_ rule: BrightnessSchedule.Rule, _ edit: (inout BrightnessSchedule.Rule) -> Void) {
        guard let index = service.schedule.rules.firstIndex(where: { $0.id == rule.id }) else { return }
        edit(&service.schedule.rules[index])
    }

    private func add() {
        service.schedule.rules.append(.init(moment: .time(12 * 60), level: 70))
    }

    private func time(_ rule: BrightnessSchedule.Rule, _ minute: Int) -> Binding<Date> {
        Binding(
            get: { date(minute) },
            set: { picked in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: picked)
                change(rule) { $0.moment = .time((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) }
            }
        )
    }

    // MARK: Words

    private func name(_ moment: BrightnessSchedule.Moment) -> String {
        switch moment {
        case .sunrise: return L10n.t("schedule.sunrise")
        case .sunset: return L10n.t("schedule.sunset")
        case .time: return L10n.t("schedule.time")
        }
    }

    private func minute(of rule: BrightnessSchedule.Rule, _ sun: (sunrise: Double, sunset: Double)?) -> Int {
        switch rule.moment {
        case .sunrise: return Int(sun?.sunrise ?? 7 * 60)
        case .sunset: return Int(sun?.sunset ?? 19 * 60)
        case .time(let value): return value
        }
    }

    private func sunLine(_ sun: (sunrise: Double, sunset: Double)?) -> String {
        guard let sun else { return L10n.t("schedule.noSun") }
        return L10n.t("schedule.sun", clock(sun.sunrise), clock(sun.sunset))
    }

    private func label(_ level: Double) -> String {
        let value = Int(shown(level).rounded())
        return value < 0 ? "\u{2212}\(-value)" : "\(value)"
    }

    private func date(_ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }

    private func clock(_ minute: Double) -> String { clock(date(min(max(Int(minute), 0), 1439))) }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
