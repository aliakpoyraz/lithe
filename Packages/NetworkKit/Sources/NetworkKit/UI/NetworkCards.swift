import AppKit
import SwiftUI
import LitheUI

// The DPI half of the Network page, as glass cards: the state and the switch
// on top, then the sites, the rules, the test, the general settings and the
// log. Each is a card of its own so the page can lay them out in two columns
// or one, the way every other page of the window does.

// MARK: - Status

/// Whether the engine is running and why, the big switch, how it decides to
/// run, and the two actions that are about right now.
struct DPIStatusCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var supervisor: Supervisor

    var body: some View {
        LitheCard {
            VStack(alignment: .leading, spacing: LitheDesign.m) {
                HStack(spacing: LitheDesign.l) {
                    LitheBubbleFace(
                        symbol: supervisor.isActive ? "lock.shield.fill" : "lock.shield",
                        isOn: supervisor.isActive
                    )
                    VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                        Text("DPI")
                            .font(LitheDesign.headingFont)
                            .foregroundStyle(.secondary)
                        Text(stateTitle)
                            .font(LitheDesign.bigFont)
                        Text(statusReason)
                            .font(LitheDesign.smallFont)
                            .foregroundStyle(supervisor.lastError == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(LitheTone.warn.color))
                            .lineLimit(2)
                    }
                    Spacer(minLength: LitheDesign.s)
                    Toggle("", isOn: Binding(
                        get: { supervisor.mode != .forceOff },
                        set: { supervisor.mode = $0 ? .auto : .forceOff }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.large)
                    .labelsHidden()
                    .accessibilityLabel("DPI")
                }

                Divider()

                HStack(spacing: LitheDesign.m) {
                    LitheCapsulePicker(
                        selection: Binding(
                            get: { supervisor.mode == .forceOn ? RunMode.forceOn : RunMode.auto },
                            set: { supervisor.mode = $0 }
                        ),
                        options: [
                            .init(RunMode.auto, title: L10n.t("dpi.panel.automatic"), symbol: "wand.and.stars"),
                            .init(RunMode.forceOn, title: L10n.t("dpi.panel.always-on"), symbol: "bolt.fill"),
                        ],
                        fills: false
                    )
                    .disabled(supervisor.mode == .forceOff)
                    .opacity(supervisor.mode == .forceOff ? 0.45 : 1)

                    Spacer(minLength: LitheDesign.s)

                    Label(
                        supervisor.activePort == nil
                            ? L10n.t("about.engine.value")
                            : L10n.t("about.engine.listening", Bypass.engineSummary),
                        systemImage: "server.rack"
                    )
                    .font(LitheDesign.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                HStack(spacing: LitheDesign.s) {
                    // Tools like Discord's updater read the proxy environment only
                    // at launch; this restarts one of them with it in place.
                    Menu(L10n.t("dpi.panel.relaunch-with-lithe")) {
                        ForEach(supervisor.ruleAppBundleIDs, id: \.self) { bundleID in
                            Button(DPIApps.name(bundleID)) {
                                Task { await supervisor.relaunchWithProxy(bundleID: bundleID) }
                            }
                        }
                        if !supervisor.ruleAppBundleIDs.isEmpty { Divider() }
                        Button(L10n.t("dpi.panel.choose-another-app")) { pickAndRelaunch() }
                    }
                    .fixedSize()
                    .help(L10n.t("dpi.panel.some-apps-read-network"))

                    Spacer(minLength: 0)

                    if supervisor.isActive {
                        Button(L10n.t("dpi.panel.turn-off-now"), role: .destructive) { supervisor.panic() }
                            .litheButtonStyle()
                    }
                }
            }
            .padding(.vertical, LitheDesign.s)
        }
    }

    /// On while running, Off when switched off, and Automatic while it is
    /// switched on but no rule needs it yet — "Off" beside a switch that is
    /// on read as a contradiction.
    private var stateTitle: String {
        if supervisor.isActive { return L10n.t("dpi.panel.on") }
        return supervisor.mode == .forceOff ? L10n.t("dpi.panel.off") : L10n.t("dpi.panel.automatic")
    }

    private var statusReason: String {
        if let error = supervisor.lastError { return error }
        if supervisor.isActive {
            if supervisor.mode == .forceOn { return L10n.t("dpi.panel.turned-on-manually") }
            let rules = supervisor.matchedRules.joined(separator: ", ")
            return rules.isEmpty
                ? L10n.t("dpi.panel.running")
                : L10n.t("dpi.panel.running-because", "\(rules)")
        }
        if let port = supervisor.relayPort {
            let address = "\(store.config.settings.listenHost):\(port)"
            return L10n.t("dpi.panel.relay-open", address)
        }
        switch supervisor.mode {
        case .forceOff: return L10n.t("dpi.panel.turned-off-manually")
        case .forceOn: return L10n.t("dpi.panel.could-not-start")
        case .auto: return L10n.t("dpi.panel.nothing-needs-right-now")
        }
    }

    /// Any app can be picked, not only the ones in the rules.
    private func pickAndRelaunch() {
        guard let bundleID = DPIApps.pick() else { return }
        Task { await supervisor.relaunchWithProxy(bundleID: bundleID) }
    }
}

// MARK: - Sites

/// The site lists: which one, its addresses as plain rows, a field to add
/// one, and how to get past the block.
struct DPISitesCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var supervisor: Supervisor
    @State private var selection: UUID?
    @State private var newDomain = ""

    private var selectedIndex: Int? {
        let id = selection ?? store.config.groups.first?.id
        return store.config.groups.firstIndex { $0.id == id }
    }

    var body: some View {
        LitheCard(L10n.t("dpi.page.sites"), symbol: "globe") {
            HStack(spacing: LitheDesign.xs) {
                LitheIconButton(systemName: "plus", help: L10n.t("dpi.sites.new-list")) { addGroup() }
                LitheIconButton(systemName: "minus", help: L10n.t("dpi.sites.select-list")) { removeGroup() }
                    .disabled(selectedIndex == nil)
            }
        } content: {
            if store.config.groups.count > 1 {
                groupChooser
                    .padding(.vertical, LitheDesign.s)
            }

            if let index = selectedIndex {
                let binding = $store.config.groups[index]
                LitheSettingRow(L10n.t("dpi.sites.list-name")) {
                    TextField("", text: binding.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: LitheDesign.cardColumnMin * 0.7)
                }
                LitheToggleRow(L10n.t("dpi.sites.use-this-list"), isOn: binding.enabled)

                ForEach(Array(binding.wrappedValue.domains.enumerated()), id: \.offset) { offset, domain in
                    HStack(spacing: LitheDesign.m) {
                        Image(systemName: "globe")
                            .font(LitheDesign.symbolFont)
                            .foregroundStyle(.secondary)
                            .frame(width: LitheDesign.iconColumn)
                        Text(domain)
                            .font(LitheDesign.bodyFont)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: LitheDesign.s)
                        LitheIconButton(systemName: "trash", help: L10n.t("dpi.sites.addresses.header")) {
                            guard store.config.groups[index].domains.indices.contains(offset) else { return }
                            store.config.groups[index].domains.remove(at: offset)
                            supervisor.applyConfigChange()
                        }
                    }
                    .frame(minHeight: LitheDesign.navRowHeight)
                }
                if binding.wrappedValue.domains.isEmpty {
                    Text(L10n.t("dpi.sites.no-addresses-yet-type"))
                        .litheFootnote()
                        .padding(.vertical, LitheDesign.s)
                }

                HStack(spacing: LitheDesign.s) {
                    HStack(spacing: LitheDesign.xs) {
                        Image(systemName: "plus")
                            .font(LitheDesign.symbolFont)
                            .foregroundStyle(.secondary)
                        TextField(L10n.t("dpi.sites.blocked-site-com"), text: $newDomain)
                            .textFieldStyle(.plain)
                            .font(LitheDesign.bodyFont)
                            .onSubmit { addDomain(to: index) }
                    }
                    .padding(.horizontal, LitheDesign.m)
                    .frame(height: LitheDesign.fieldHeight)
                    .background(LitheDesign.wash, in: Capsule())
                    Button(L10n.t("dpi.sites.add")) { addDomain(to: index) }
                        .litheButtonStyle(prominent: true)
                        .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.vertical, LitheDesign.s)

                methodChooser(index: index)

                if store.config.settings.advancedMode {
                    advanced(index: index)
                }
            } else {
                Text(L10n.t("dpi.sites.select-list"))
                    .litheFootnote()
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    @ViewBuilder
    private var groupChooser: some View {
        let groups = store.config.groups
        let binding = Binding<UUID>(
            get: { selection ?? groups.first?.id ?? UUID() },
            set: { selection = $0 }
        )
        let menu = Picker("", selection: binding) {
            ForEach(groups) { Text($0.name).tag($0.id) }
        }
        .litheMenuPicker()
        if groups.count <= 4 {
            // A capsule while the names fit, a menu once they do not.
            ViewThatFits(in: .horizontal) {
                LitheCapsulePicker(
                    selection: binding,
                    options: groups.map { .init($0.id, title: $0.name, symbol: $0.enabled ? "checkmark.circle.fill" : "circle") },
                    fills: false
                )
                menu
            }
        } else {
            menu
        }
    }

    private func methodChooser(index: Int) -> some View {
        let group = store.config.groups[index]
        let presets = BypassPreset.allCases.filter { $0 != .custom || group.preset == .custom || store.config.settings.advancedMode }
        let binding = Binding<BypassPreset>(
            get: { group.preset },
            set: { newValue in
                store.config.groups[index].apply(preset: newValue)
                supervisor.applyConfigChange()
            }
        )
        return VStack(alignment: .leading, spacing: LitheDesign.s) {
            Text(L10n.t("dpi.sites.how-unblock"))
                .font(LitheDesign.bodyFont)
            // A capsule while the names fit, a menu once they do not.
            ViewThatFits(in: .horizontal) {
                LitheCapsulePicker(
                    selection: binding,
                    options: presets.map { .init($0, title: $0.label) },
                    fills: false
                )
                Picker("", selection: binding) {
                    ForEach(presets) { Text($0.label).tag($0) }
                }
                .litheMenuPicker()
            }
            Text(group.preset.hint).litheFootnote()
            Text(L10n.t("dpi.sites.if-site-still-will")).litheFootnote()
        }
        .padding(.vertical, LitheDesign.s)
    }

    @ViewBuilder
    private func advanced(index: Int) -> some View {
        let binding = $store.config.groups[index]
        LitheSettingRow(L10n.t("dpi.sites.name-resolution")) {
            Picker("", selection: binding.dnsMode) {
                ForEach(DNSMode.allCases) { Text($0.label).tag($0) }
            }
            .litheMenuPicker()
        }
        LitheSettingRow(L10n.t("dpi.sites.fragmentation")) {
            Picker("", selection: binding.splitMode) {
                ForEach(SplitMode.selectable) { Text($0.label).tag($0) }
            }
            .litheMenuPicker()
        }
        if binding.wrappedValue.splitMode == .chunk {
            LitheSettingRow(L10n.t("dpi.sites.chunk-size", "\(binding.wrappedValue.chunkSize)")) {
                LitheStepper(
                    "\(binding.wrappedValue.chunkSize)",
                    canDecrement: binding.wrappedValue.chunkSize > 1,
                    canIncrement: binding.wrappedValue.chunkSize < 100,
                    decrement: { store.config.groups[index].chunkSize -= 1 },
                    increment: { store.config.groups[index].chunkSize += 1 }
                )
            }
        }
        HStack {
            Spacer()
            Button(L10n.t("dpi.sites.apply")) {
                store.config.groups[index].preset = .custom
                supervisor.applyConfigChange()
            }
            .litheButtonStyle()
        }
        .padding(.vertical, LitheDesign.s)
    }

    private func addGroup() {
        var group = DomainGroup(name: L10n.t("dpi.sites.new-list"),
                                priority: (store.config.groups.map(\.priority).max() ?? 10) + 10)
        group.apply(preset: .standard)
        store.config.groups.append(group)
        selection = group.id
    }

    private func removeGroup() {
        guard let index = selectedIndex else { return }
        store.config.groups.remove(at: index)
        selection = store.config.groups.first?.id
        supervisor.applyConfigChange()
    }

    private func addDomain(to index: Int) {
        let value = newDomain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return }
        // Kullanıcı tam adres yapıştırırsa şemayı ve yolu at.
        let cleaned = value
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/").first.map(String.init) ?? value
        guard !store.config.groups[index].domains.contains(cleaned) else {
            newDomain = ""
            return
        }
        store.config.groups[index].domains.append(cleaned)
        newDomain = ""
        supervisor.applyConfigChange()
    }
}

// MARK: - Rules

/// When the engine turns itself on: while an app is open, on a network, or at
/// certain hours. A rule is one row; clicking it opens its editor in place.
struct DPIRulesCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var supervisor: Supervisor
    @State private var expanded: UUID?

    var body: some View {
        LitheCard(L10n.t("dpi.page.when"), symbol: "clock") {
            Menu {
                Button(L10n.t("dpi.when.while-app-open")) { add(.app(bundleIDs: [])) }
                Button(L10n.t("dpi.when.on-certain-network")) { add(.network(ssids: [], serviceNames: [])) }
                Button(L10n.t("dpi.when.during-certain-hours")) {
                    add(.schedule(days: [], startMinute: 20 * 60, endMinute: 23 * 60))
                }
            } label: {
                Image(systemName: "plus")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        } content: {
            if store.config.rules.isEmpty {
                Text(L10n.t("dpi.when.use-plus-button-on"))
                    .litheFootnote()
                    .padding(.vertical, LitheDesign.s)
            }
            ForEach(store.config.rules) { rule in
                row(rule)
            }
        }
        .onChange(of: store.config.rules) { supervisor.evaluate() }
    }

    private func row(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            HStack(spacing: LitheDesign.m) {
                Button {
                    withAnimation(LitheDesign.motion) { expanded = expanded == rule.id ? nil : rule.id }
                } label: {
                    HStack(spacing: LitheDesign.m) {
                        Image(systemName: symbol(rule.trigger))
                            .font(LitheDesign.symbolFont)
                            .foregroundStyle(.secondary)
                            .frame(width: LitheDesign.iconColumn)
                        VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                            Text(rule.name)
                                .font(LitheDesign.bodyFont)
                                .lineLimit(1)
                            Text(describe(rule.trigger))
                                .font(LitheDesign.captionFont)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Image(systemName: expanded == rule.id ? "chevron.down" : "chevron.right")
                            .font(LitheDesign.markFont)
                            .foregroundStyle(.tertiary)
                        Spacer(minLength: LitheDesign.s)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                LitheSwitch(binding(rule.id, \.enabled, fallback: false), label: rule.name)
            }
            .frame(minHeight: LitheDesign.rowHeight)

            if expanded == rule.id {
                editor(rule)
                    .padding(.leading, LitheDesign.iconColumn + LitheDesign.m)
                    .padding(.bottom, LitheDesign.s)
            }
        }
    }

    @ViewBuilder
    private func editor(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            HStack(spacing: LitheDesign.s) {
                TextField(L10n.t("dpi.when.name"), text: binding(rule.id, \.name, fallback: ""))
                    .textFieldStyle(.roundedBorder)
                LitheIconButton(systemName: "trash", help: L10n.t("dpi.when.select-rule")) { remove(rule.id) }
            }

            switch rule.trigger {
            case .app(let bundleIDs):
                Text(L10n.t("dpi.when.while-these-apps-open")).font(LitheDesign.smallFont.weight(.semibold))
                ForEach(bundleIDs, id: \.self) { id in
                    HStack(spacing: LitheDesign.s) {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable()
                                .frame(width: LitheDesign.markSize, height: LitheDesign.markSize)
                        }
                        Text(DPIApps.name(id)).font(LitheDesign.bodyFont)
                        Spacer()
                        LitheIconButton(systemName: "trash", help: L10n.t("dpi.when.choose-app")) {
                            setTrigger(rule.id, .app(bundleIDs: bundleIDs.filter { $0 != id }))
                        }
                    }
                }
                Button(L10n.t("dpi.when.choose-app")) { pickApp(for: rule.id) }
                    .litheButtonStyle()
                Text(L10n.t("dpi.when.turns-on-moment-app")).litheFootnote()

            case .network(let ssids, let services):
                Text(L10n.t("dpi.when.wi-fi-network")).font(LitheDesign.smallFont.weight(.semibold))
                ForEach(ssids, id: \.self) { ssid in
                    HStack {
                        Text(ssid).font(LitheDesign.bodyFont)
                        Spacer()
                        LitheIconButton(systemName: "trash", help: L10n.t("dpi.when.wi-fi-network")) {
                            setTrigger(rule.id, .network(ssids: ssids.filter { $0 != ssid }, serviceNames: services))
                        }
                    }
                }
                if let current = supervisor.currentSSID {
                    Button(L10n.t("dpi.when.add-current-network", "\(current)")) {
                        guard !ssids.contains(current) else { return }
                        setTrigger(rule.id, .network(ssids: ssids + [current], serviceNames: services))
                    }
                    .litheButtonStyle()
                } else {
                    Text(L10n.t("dpi.when.cannot-read-wi-fi"))
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(LitheTone.warn.color)
                }
                Text(L10n.t("dpi.when.connection-type")).font(LitheDesign.smallFont.weight(.semibold))
                ForEach(supervisor.activeServices, id: \.self) { service in
                    LitheToggleRow(service, isOn: Binding(
                        get: { services.contains(service) },
                        set: { on in
                            let updated = on ? services + [service] : services.filter { $0 != service }
                            setTrigger(rule.id, .network(ssids: ssids, serviceNames: updated))
                        }
                    ))
                }

            case .schedule(let days, let start, let end):
                Text(L10n.t("dpi.when.days")).font(LitheDesign.smallFont.weight(.semibold))
                HStack(spacing: LitheDesign.xs) {
                    ForEach(1...7, id: \.self) { day in
                        Toggle(L10n.t("dpi.when.day.\(day)"), isOn: Binding(
                            get: { days.contains(day) },
                            set: { on in
                                var updated = days
                                if on { updated.insert(day) } else { updated.remove(day) }
                                setTrigger(rule.id, .schedule(days: updated, startMinute: start, endMinute: end))
                            }
                        ))
                        .toggleStyle(.button)
                    }
                }
                Text(L10n.t("dpi.when.if-pick-no-days")).litheFootnote()
                Text(L10n.t("dpi.when.hours")).font(LitheDesign.smallFont.weight(.semibold))
                HStack(spacing: LitheDesign.m) {
                    LitheStepper(
                        Self.format(start),
                        canDecrement: start > 0,
                        canIncrement: start < 1439,
                        decrement: { setTrigger(rule.id, .schedule(days: days, startMinute: max(start - 15, 0), endMinute: end)) },
                        increment: { setTrigger(rule.id, .schedule(days: days, startMinute: min(start + 15, 1439), endMinute: end)) }
                    )
                    Text("–").foregroundStyle(.secondary)
                    LitheStepper(
                        Self.format(end),
                        canDecrement: end > 0,
                        canIncrement: end < 1439,
                        decrement: { setTrigger(rule.id, .schedule(days: days, startMinute: start, endMinute: max(end - 15, 0))) },
                        increment: { setTrigger(rule.id, .schedule(days: days, startMinute: start, endMinute: min(end + 15, 1439))) }
                    )
                }
                Text(L10n.t("dpi.when.if-end-earlier-than")).litheFootnote()
            }
        }
    }

    private func symbol(_ trigger: Trigger) -> String {
        switch trigger {
        case .app: return "app.badge"
        case .network: return "wifi"
        case .schedule: return "clock"
        }
    }

    private func describe(_ trigger: Trigger) -> String {
        switch trigger {
        case .app(let ids):
            return ids.isEmpty
                ? L10n.t("dpi.when.no-app-chosen")
                : L10n.t("dpi.when.app-s", "\(ids.count)")
        case .network(let ssids, let services):
            let count = ssids.count + services.count
            return count == 0 ? L10n.t("dpi.when.no-network-chosen")
                              : L10n.t("dpi.when.network-s", "\(count)")
        case .schedule(_, let start, let end):
            return "\(Self.format(start)) – \(Self.format(end))"
        }
    }

    private static func format(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    /// A binding by id rather than by index: a row can outlive its index when
    /// the rule above it is deleted.
    private func binding<Value>(_ id: UUID, _ keyPath: WritableKeyPath<AutomationRule, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { store.config.rules.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
            set: { value in
                guard let index = store.config.rules.firstIndex(where: { $0.id == id }) else { return }
                store.config.rules[index][keyPath: keyPath] = value
            }
        )
    }

    private func setTrigger(_ id: UUID, _ trigger: Trigger) {
        guard let index = store.config.rules.firstIndex(where: { $0.id == id }) else { return }
        store.config.rules[index].trigger = trigger
    }

    private func add(_ trigger: Trigger) {
        let rule = AutomationRule(name: L10n.t("dpi.when.new-rule"), trigger: trigger)
        store.config.rules.append(rule)
        expanded = rule.id
    }

    private func remove(_ id: UUID) {
        store.config.rules.removeAll { $0.id == id }
        if expanded == id { expanded = nil }
        supervisor.evaluate()
    }

    /// Uygulamayı kullanıcı seçer, paket kimliğini biz okuruz. Kimliği elle
    /// yazdırmak hata kaynağı (com.hnc.Discord gibi tahmin edilemez).
    private func pickApp(for id: UUID) {
        guard let bundleID = DPIApps.pick(),
              let index = store.config.rules.firstIndex(where: { $0.id == id }),
              case .app(let ids) = store.config.rules[index].trigger,
              !ids.contains(bundleID) else { return }
        store.config.rules[index].trigger = .app(bundleIDs: ids + [bundleID])
        if store.config.rules[index].name == L10n.t("dpi.when.new-rule") {
            store.config.rules[index].name = L10n.t("dpi.when.while-open", DPIApps.name(bundleID))
        }
    }
}

// MARK: - Test

/// Tries every address normally and through the engine, and says in a
/// sentence what that means.
struct DPITestCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var supervisor: Supervisor
    @EnvironmentObject var diagnostics: Diagnostics

    private var domains: [String] {
        store.config.groups.filter(\.enabled).flatMap(\.domains)
    }

    var body: some View {
        LitheCard(L10n.t("dpi.page.test"), symbol: "checkmark.seal") {
            HStack(spacing: LitheDesign.s) {
                Button(diagnostics.running
                       ? L10n.t("dpi.test.testing")
                       : L10n.t("dpi.test.test-sites")) {
                    diagnostics.run(domains: domains,
                                    host: store.config.settings.listenHost,
                                    port: supervisor.activePort ?? store.config.settings.listenPort,
                                    proxyLive: supervisor.isActive)
                }
                .litheButtonStyle(prominent: true)
                .disabled(diagnostics.running || domains.isEmpty)
                if diagnostics.running { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            .padding(.vertical, LitheDesign.s)

            if !supervisor.isActive {
                Text(L10n.t("dpi.test.lithe-off-only-normal"))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.warn.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, LitheDesign.s)
            }

            if diagnostics.checks.isEmpty {
                VStack(alignment: .leading, spacing: LitheDesign.xs) {
                    Text(L10n.t("dpi.test.no-test-yet")).font(LitheDesign.bodyFont)
                    Text(L10n.t("dpi.test.each-address-tried-normally")).litheFootnote()
                }
                .padding(.vertical, LitheDesign.s)
            }
            ForEach(diagnostics.checks) { check in
                HStack(alignment: .top, spacing: LitheDesign.m) {
                    Image(systemName: icon(for: check))
                        .font(LitheDesign.symbolFont)
                        .foregroundStyle(color(for: check))
                        .frame(width: LitheDesign.iconColumn)
                    VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                        Text(check.domain).font(LitheDesign.bodyFont.weight(.medium))
                        Text(verdict(for: check)).litheFootnote()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, LitheDesign.s)
            }
        }
    }

    /// Dört olası durumun her biri için tek cümlelik karar.
    private func verdict(for check: DomainCheck) -> String {
        guard let direct = check.direct else { return L10n.t("dpi.test.waiting") }
        let proxied = check.throughProxy

        if direct.ok && proxied == nil { return L10n.t("dpi.test.already-works-lithe-not") }
        if !direct.ok && proxied == nil { return L10n.t("dpi.test.blocked-turn-lithe-on", "\(direct.detail)") }
        guard let proxied else { return L10n.t("dpi.test.waiting") }
        if proxied.ok && !direct.ok { return L10n.t("dpi.test.blocked-but-lithe-opens") }
        if proxied.ok && direct.ok { return L10n.t("dpi.test.works-either-way") }
        return L10n.t("dpi.test.still-blocked-with-lithe", "\(proxied.detail)")
    }

    private func icon(for check: DomainCheck) -> String {
        guard let direct = check.direct else { return "clock" }
        if let proxied = check.throughProxy {
            if proxied.ok { return direct.ok ? "checkmark.circle.fill" : "lock.shield.fill" }
            return "xmark.circle.fill"
        }
        return direct.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
    }

    private func color(for check: DomainCheck) -> Color {
        guard let direct = check.direct else { return .secondary }
        if let proxied = check.throughProxy {
            return proxied.ok ? LitheTone.ok.color : LitheTone.bad.color
        }
        return direct.ok ? LitheTone.ok.color : LitheTone.warn.color
    }
}

// MARK: - General

/// Compatibility, the advanced switches and the port, and which network the
/// settings are following.
struct DPIGeneralCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var supervisor: Supervisor

    var body: some View {
        LitheCard(L10n.t("dpi.page.general"), symbol: "gearshape") {
            LitheToggleRow(
                L10n.t("dpi.settings.extra-support-some-apps"),
                hint: L10n.t("dpi.settings.few-apps-like-discord"),
                isOn: Binding(
                    get: { store.config.settings.manageProxyEnvVars },
                    set: { newValue in
                        store.config.settings.manageProxyEnvVars = newValue
                        // Anahtar açıldığında motorun yeniden başlaması şart;
                        // aksi halde ortam değişkeni hiç kurulmuyordu.
                        supervisor.applyConfigChange()
                    }
                )
            )
            if store.config.settings.manageProxyEnvVars {
                // The variable reaches only processes started after it is set,
                // and they keep it until they exit.
                Text(L10n.t("dpi.settings.restart-terminals")).litheFootnote()
            }
            LitheToggleRow(L10n.t("dpi.settings.show-advanced-settings"), isOn: $store.config.settings.advancedMode)
            if store.config.settings.advancedMode {
                LitheToggleRow(L10n.t("dpi.settings.switch-port-automatically-if"), isOn: $store.config.settings.autoPort)
                LitheSettingRow(L10n.t("dpi.settings.port"), hint: L10n.t("dpi.settings.default-18080-common-ports")) {
                    TextField("", value: Binding(
                        get: { store.config.settings.listenPort },
                        set: { store.config.settings.listenPort = Supervisor.sanitizePort($0) }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: LitheDesign.stepperValueWidth * 1.6)
                    .multilineTextAlignment(.trailing)
                    Button(L10n.t("dpi.settings.apply")) { supervisor.applyConfigChange() }
                        .litheButtonStyle()
                }
            }
            VStack(alignment: .leading, spacing: LitheDesign.xs) {
                if supervisor.activeServices.isEmpty {
                    Text(L10n.t("dpi.settings.no-active-network-found"))
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(LitheTone.warn.color)
                } else {
                    Text(L10n.t("dpi.settings.connected-via", supervisor.activeServices.joined(separator: ", ")))
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                }
                Text(L10n.t("dpi.settings.settings-follow-when-switch")).litheFootnote()
            }
            .padding(.vertical, LitheDesign.s)
        }
    }
}

// MARK: - Log

/// The engine's own log, newest at the bottom, in a window of fixed height
/// that scrolls itself.
struct DPILogCard: View {
    @ObservedObject private var log = Log.shared

    var body: some View {
        LitheCard(L10n.t("dpi.page.log"), symbol: "text.alignleft") {
            Button(L10n.t("dpi.log.open-log-folder")) {
                NSWorkspace.shared.selectFile(Paths.appLog.path, inFileViewerRootedAtPath: Paths.logs.path)
            }
            .litheButtonStyle()
        } content: {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: LitheDesign.xs) {
                        ForEach(log.entries) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: LitheDesign.s) {
                                Text(entry.date, format: .dateTime.hour().minute().second())
                                    .foregroundStyle(.secondary)
                                Text(entry.level.rawValue)
                                    .foregroundStyle(color(for: entry.level))
                                Text(entry.message)
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                            }
                            .font(LitheDesign.captionFont.monospaced())
                            .id(entry.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, LitheDesign.s)
                }
                .frame(height: LitheDesign.logHeight)
                .onAppear {
                    if let last = log.entries.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
                .onChange(of: log.entries.count) {
                    if let last = log.entries.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .info: return .secondary
        case .warn: return LitheTone.warn.color
        case .error: return LitheTone.bad.color
        }
    }
}

// MARK: - Apps

/// Picking an app and naming it, shared by the status card and the rules.
@MainActor
enum DPIApps {

    static func name(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID
        }
        return url.deletingPathExtension().lastPathComponent
    }

    static func pick() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}
