import AppKit
import NetworkKit
import SwiftUI
import UpkeepKit
import LitheUI

/// Lithe's one window: everything that is set once and left alone.
///
/// A slab of glass on the desktop with a second, clearer slab floating inside
/// it for the sidebar; each page is a large title over glass cards, two
/// columns of them when the window is wide enough and one when it is not.
///
/// An AppKit window rather than a SwiftUI `Window` scene because it is opened
/// from places that have no SwiftUI environment: the command palette, a hotkey,
/// a `lithe://` URL.
@MainActor
enum LitheWindow {

    enum Section: String, CaseIterable, Identifiable {
        case displays, audio, desktop, power, upkeep, network, health, menuBar, settings

        var id: String { rawValue }
        var title: String { L10n.t("window.section.\(rawValue)") }
        var subtitle: String { L10n.t("window.subtitle.\(rawValue)") }

        var symbol: String {
            switch self {
            case .displays: return "display"
            case .audio: return "speaker.wave.2"
            case .desktop: return "macwindow"
            case .power: return "bolt"
            case .upkeep: return "wrench.adjustable"
            case .network: return "network"
            case .health: return "stethoscope"
            case .menuBar: return "menubar.rectangle"
            case .settings: return "gearshape"
            }
        }

        /// The sidebar's three groups, in the order someone reaches for them.
        static let groups: [(key: String, sections: [Section])] = [
            ("window.group.mac", [.displays, .audio, .desktop, .power]),
            ("window.group.tools", [.upkeep, .network]),
            ("window.group.lithe", [.health, .menuBar, .settings]),
        ]

        /// Accepts the page names of earlier versions too, so a saved
        /// `lithe://window?section=dpi` shortcut keeps landing somewhere.
        init?(name: String) {
            switch name {
            case "system": self = .desktop
            case "dpi": self = .network
            case "about": self = .settings
            default: self.init(rawValue: name)
            }
        }
    }

    @MainActor
    final class Router: ObservableObject {
        @Published var section: Section = .displays
        @Published var showsNews = false
    }

    static let router = Router()
    private static var window: NSWindow?
    private static let lifecycle = Lifecycle()

    static var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    /// The Settings page with what the last update brought over it.
    static func showNews() {
        show(.settings)
        router.showsNews = true
    }

    static func show(_ section: Section = .displays) {
        router.section = section
        reopen()
    }

    /// Brings the window back on the page it was left on: the Dock tile, the
    /// app switcher.
    static func reopen() {
        // While the window is open Lithe is an ordinary app: in the Dock and
        // in ⌘Tab. A menu bar app's window that falls behind another app's
        // otherwise has no way back to the front, and looked as if it had
        // vanished.
        NSApp.setActivationPolicy(.regular)

        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        create()
    }

    /// Back to a menu bar app once the window is gone.
    @MainActor
    private final class Lifecycle: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            if !WelcomeWindow.isOpen, !TrackpadTourWindow.isOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }

    private static func create() {
        let created = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: LitheDesign.windowDefaultWidth, height: LitheDesign.windowDefaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.title = L10n.t("app.name")
        // The page says what it is; a second "Lithe" above it says nothing.
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        // Clear, so the glass slab below is all there is: the desktop shows
        // through it.
        created.isOpaque = false
        created.backgroundColor = .clear
        // An empty toolbar for its title bar: as tall as the sidebar's head,
        // so the traffic lights sit inside the floating sidebar rather than
        // on its edge, and the window takes the rounder corners of a window
        // with a toolbar.
        let toolbar = NSToolbar(identifier: "LitheWindow")
        toolbar.showsBaselineSeparator = false
        created.toolbar = toolbar
        created.toolbarStyle = .unified
        created.isReleasedWhenClosed = false
        created.hidesOnDeactivate = false
        created.level = .normal
        created.delegate = lifecycle
        created.contentMinSize = NSSize(width: LitheDesign.windowMinWidth, height: LitheDesign.windowMinHeight)
        created.setFrameAutosaveName("LitheWindow")
        created.center()

        let host = NSHostingView(
            rootView: LitheWindowView()
                .environmentObject(router)
                .environment(DisplayCenter.shared)
                .environment(ScrollService.shared)
        )
        created.contentView = LitheGlass.backdrop(holding: host, cornerRadius: LitheDesign.windowRadius)
        window = created

        NSApp.activate(ignoringOtherApps: true)
        created.makeKeyAndOrderFront(nil)
    }
}

struct LitheWindowView: View {

    @EnvironmentObject private var router: LitheWindow.Router
    @Environment(DisplayCenter.self) private var center
    @Environment(ScrollService.self) private var scroll

    private let health = HealthService.shared

    var body: some View {
        HStack(spacing: 0) {
            LitheSidebar(issueCount: issueCount)
                .frame(width: LitheDesign.sidebarWidth)
                .padding([.top, .bottom, .leading], LitheDesign.sidebarMargin)

            detail(router.section)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        // The sidebar reaches up under the transparent title bar, so the
        // traffic lights sit inside it.
        .ignoresSafeArea()
        .frame(minWidth: LitheDesign.windowMinWidth, minHeight: LitheDesign.windowMinHeight)
        // The strings bundle is invisible to SwiftUI; without this the window
        // keeps its old language until it is closed and opened again.
        .id(center.settings.language.rawValue)
        .onAppear { health.refresh() }
        .sheet(isPresented: $router.showsNews) { WhatsNewView() }
    }

    private var issueCount: Int {
        health.checks.filter { $0.level == .problem || $0.level == .warning }.count
    }

    @ViewBuilder
    private func detail(_ section: LitheWindow.Section) -> some View {
        switch section {
        case .displays:
            LithePage(section) { DisplaysPage() }
        case .audio:
            LithePage(section) { AudioPage() }
        case .desktop:
            LithePage(section) { DesktopPage().environment(scroll) }
        case .power:
            LithePage(section) { PowerPage() }
        case .upkeep:
            LithePage(section) { UpkeepPage() }
        case .network:
            LithePage(section) { NetworkPage() }
        case .health:
            LithePage(section) { HealthView() }
        case .menuBar:
            LithePage(section) { MenuBarPage() }
        case .settings:
            LithePage(section) { SettingsView().environment(center) }
        }
    }
}

// MARK: - Sidebar

/// The floating glass column: search, the three groups, and a lens that
/// slides to the page that is open.
private struct LitheSidebar: View {

    @EnvironmentObject private var router: LitheWindow.Router
    let issueCount: Int

    @State private var query = ""
    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            // Room for the traffic lights, which the title bar draws here.
            Color.clear.frame(height: LitheDesign.titlebarHeight - LitheDesign.sidebarMargin - LitheDesign.s)

            search

            ScrollView {
                VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                    ForEach(groups, id: \.key) { group in
                        Text(L10n.t(group.key))
                            .font(LitheDesign.captionFont.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, LitheDesign.m)
                            .padding(.top, LitheDesign.m)
                            .padding(.bottom, LitheDesign.xs / 2)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.sections) { section in
                            row(section)
                        }
                    }
                }
                .padding(.bottom, LitheDesign.s)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)
            // Pinned to the sidebar's foot: the list scrolls above it and it
            // stays where it is.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SidebarFooter()
            }
        }
        .padding(.horizontal, LitheDesign.s)
        .frame(maxHeight: .infinity, alignment: .top)
        .litheGlass(RoundedRectangle(cornerRadius: LitheDesign.sidebarRadius, style: .continuous))
        .onMoveCommand { direction in
            let all = groups.flatMap(\.sections)
            guard let index = all.firstIndex(of: router.section) else { return }
            switch direction {
            case .up where index > 0: select(all[index - 1])
            case .down where index < all.count - 1: select(all[index + 1])
            default: break
            }
        }
    }

    private var search: some View {
        HStack(spacing: LitheDesign.xs) {
            Image(systemName: "magnifyingglass")
                .font(LitheDesign.symbolFont)
                .foregroundStyle(.secondary)
            TextField(L10n.t("panel.search"), text: $query)
                .textFieldStyle(.plain)
                .font(LitheDesign.bodyFont)
                .onSubmit {
                    if let first = groups.first?.sections.first { select(first) }
                }
        }
        .padding(.horizontal, LitheDesign.m)
        .frame(height: LitheDesign.fieldHeight)
        .background(LitheDesign.wash, in: Capsule())
    }

    /// The groups, narrowed to the pages whose name or description matches
    /// the search.
    private var groups: [(key: String, sections: [LitheWindow.Section])] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return LitheWindow.Section.groups }
        return LitheWindow.Section.groups.compactMap { group in
            let matching = group.sections.filter {
                $0.title.localizedStandardContains(needle) || $0.subtitle.localizedStandardContains(needle)
            }
            return matching.isEmpty ? nil : (group.key, matching)
        }
    }

    private func row(_ section: LitheWindow.Section) -> some View {
        let selected = router.section == section
        return Button {
            select(section)
        } label: {
            HStack(spacing: LitheDesign.m) {
                Image(systemName: section.symbol)
                    .font(LitheDesign.navSymbolFont)
                    .symbolVariant(selected ? .fill : .none)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: LitheDesign.iconColumn)
                Text(section.title)
                    .font(selected ? LitheDesign.headingFont : LitheDesign.bodyFont)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: LitheDesign.xs)
                if section == .health, issueCount > 0 {
                    Text("\(issueCount)")
                        .font(LitheDesign.captionFont.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, LitheDesign.xs)
                        .frame(minWidth: LitheDesign.markSize, minHeight: LitheDesign.markSize)
                        .background(LitheTone.bad.color, in: Capsule())
                }
            }
            .padding(.horizontal, LitheDesign.m)
            .frame(height: LitheDesign.navRowHeight)
            .background {
                if selected {
                    Color.clear
                        .litheGlass(Capsule(), role: .lens)
                        .matchedGeometryEffect(id: "lens", in: lens)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func select(_ section: LitheWindow.Section) {
        guard section != router.section else { return }
        withAnimation(reduceMotion ? nil : LitheDesign.spring) { router.section = section }
    }
}

/// The sidebar's foot: what this is and which version, and the way out to
/// the code, the website and the documentation. A click on the name opens the
/// About popover.
private struct SidebarFooter: View {

    @State private var showingAbout = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            // One line while it fits; the links drop under the name when the
            // sidebar cannot hold both.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: LitheDesign.s) {
                    identity
                    Spacer(minLength: LitheDesign.xs)
                    links
                }
                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    identity
                    links
                }
            }
            .padding(.horizontal, LitheDesign.xs)
            .padding(.vertical, LitheDesign.m)
        }
    }

    private var identity: some View {
        Button {
            showingAbout.toggle()
        } label: {
            HStack(spacing: LitheDesign.s) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: LitheDesign.xl, height: LitheDesign.xl)
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.t("app.name"))
                        .font(LitheDesign.headingFont)
                    Text(AppVersion.short)
                        .font(LitheDesign.captionFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.t("about.title"))
        .popover(isPresented: $showingAbout, arrowEdge: .trailing) {
            AboutPopover()
        }
    }

    private var links: some View {
        HStack(spacing: LitheDesign.xs) {
            LitheRoundButton(image: Image("GitHubMark"), help: L10n.t("links.github")) {
                NSWorkspace.shared.open(Links.github)
            }
            LitheRoundButton(systemName: "globe", help: L10n.t("links.website")) {
                NSWorkspace.shared.open(Links.website)
            }
            LitheRoundButton(systemName: "book", help: L10n.t("links.docs")) {
                NSWorkspace.shared.open(Links.docs)
            }
        }
        .fixedSize()
    }
}

/// The version as the bundle states it.
enum AppVersion {
    static var short: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}

/// About Lithe, opened from the sidebar's foot: the tagline, the credits, the
/// licence, the DPI engine and the folders Lithe keeps its files in.
private struct AboutPopover: View {

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.m) {
            HStack(spacing: LitheDesign.m) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: LitheDesign.bubbleSize, height: LitheDesign.bubbleSize)
                VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                    Text(L10n.t("app.name"))
                        .font(LitheDesign.titleFont)
                    Text(L10n.t("about.version", AppVersion.short, AppVersion.build))
                        .font(LitheDesign.smallFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Text(L10n.t("about.tagline")).litheFootnote()

            LitheRows {
                LitheSettingRow(L10n.t("about.license")) {
                    Link(L10n.t("about.repository"), destination: Links.github)
                        .font(LitheDesign.bodyFont)
                }
                // The engine's address and files live here rather than on a
                // screen of their own: one About is enough.
                LitheSettingRow(L10n.t("about.engine"), detail: L10n.t("about.engine.listening", Bypass.engineSummary)) {
                    Text(L10n.t("about.engine.value"))
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                }
                LitheSettingRow(L10n.t("about.files")) {
                    Button(L10n.t("about.files.config")) { Bypass.revealConfigFolder() }
                        .litheButtonStyle()
                    Button(L10n.t("about.files.log")) { Bypass.revealLogFolder() }
                        .litheButtonStyle()
                }
            }

            Text(L10n.t("about.credits")).litheFootnote()
            Text(L10n.t("about.copyright")).litheFootnote()
        }
        .padding(LitheDesign.l)
        .frame(width: LitheDesign.promptWidth + LitheDesign.xl * 2)
    }
}

// MARK: - Page chrome

/// One page of the window: a large title and a line saying what is on it,
/// then the content.
///
/// A page that `scrolls` puts title and cards in one scroll view. One that
/// does not hands its content the rest of the window, and that content brings
/// its own scrolling — a list asked to live inside another scroll view has no
/// height to measure itself against and collapses; the DPI site list once
/// came out empty exactly this way.
struct LithePage<Content: View>: View {

    private let section: LitheWindow.Section
    private let scrolls: Bool
    private let content: Content

    init(_ section: LitheWindow.Section, scrolls: Bool = true, @ViewBuilder content: () -> Content) {
        self.section = section
        self.scrolls = scrolls
        self.content = content()
    }

    var body: some View {
        if scrolls {
            ScrollView {
                VStack(alignment: .leading, spacing: LitheDesign.l) {
                    header
                    content
                }
                .padding(.horizontal, LitheDesign.pageInset)
                .padding(.top, LitheDesign.titlebarHeight)
                .padding(.bottom, LitheDesign.xl)
                .frame(maxWidth: LitheDesign.pageMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        } else {
            VStack(alignment: .leading, spacing: LitheDesign.l) {
                header
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, LitheDesign.pageInset)
            .padding(.top, LitheDesign.titlebarHeight)
            .padding(.bottom, LitheDesign.l)
            .frame(maxWidth: LitheDesign.pageMaxWidth, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: LitheDesign.xs) {
            Text(section.title)
                .font(LitheDesign.pageFont)
                .accessibilityAddTraits(.isHeader)
            Text(section.subtitle)
                .font(LitheDesign.bodyFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, LitheDesign.xs)
    }
}

// MARK: - Displays

private struct DisplaysPage: View {

    @Environment(DisplayCenter.self) private var center
    @State private var showingSaveSheet = false
    @State private var selectedUUID: String?

    private let brightness = BrightnessService.shared

    private var screen: ScreenInfo? {
        center.screens.first { $0.uuid == selectedUUID } ?? center.screens.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.l) {
            if center.screens.count > 1 {
                LitheCapsulePicker(
                    selection: Binding(get: { screen?.uuid ?? "" }, set: { selectedUUID = $0 }),
                    options: center.screens.map {
                        .init($0.uuid, title: $0.name, symbol: $0.isBuiltIn ? "laptopcomputer" : "display")
                    },
                    size: .large,
                    fills: false
                )
            }

            LitheCardGrid {
                if let screen {
                    BrightnessCard(screen: screen)
                    LitheCard(screen.name, symbol: screen.isBuiltIn ? "laptopcomputer" : "display") {
                        DisplayBadges(screen: screen)
                    } content: {
                        DisplayRows(screen: screen, includesBrightness: false)
                        InputRows(screen: screen)
                            .id(screen.uuid)
                        RotationRow(screen: screen)
                        VirtualHiDPIRows(screen: screen)
                        DetachRow(screen: screen)
                    }
                } else {
                    LitheCard {
                        Text(L10n.t("empty.displays"))
                            .font(LitheDesign.bodyFont)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, LitheDesign.s)
                    }
                }
                DetachedCard()
                ExternalDisplayCard()
                BuiltInDisplaySettings()
                LitheCard(L10n.t("profiles"), symbol: "rectangle.stack") {
                    ProfilesSectionView(showingSaveSheet: $showingSaveSheet)
                }
                extraDimming
                    .litheFullWidth()
            }

            HStack(spacing: LitheDesign.s) {
                Button(L10n.t("header.rescan"), systemImage: "arrow.clockwise") {
                    center.refreshNow()
                    center.syncBrightness()
                }
                .litheButtonStyle()
                if center.isApplying {
                    ProgressView().controlSize(.small)
                }
                if let message = center.statusMessage {
                    Text(message).litheFootnote()
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear { center.syncBrightness() }
        .task(id: center.setKey) { await center.findRotatable() }
        .sheet(isPresented: $showingSaveSheet) {
            SaveProfileView()
                .environment(center)
        }
    }

    private var extraDimming: some View {
        LitheCard(L10n.t("brightness.section"), symbol: "moon.fill", footer: L10n.t("brightness.help")) {
            LitheToggleRow(L10n.t("brightness.belowZero"), isOn: Binding(
                get: { brightness.allowsBelowZero },
                set: { brightness.setAllowsBelowZero($0) }
            ))
            LitheSettingRow(L10n.t("brightness.floor")) {
                let choices = BrightnessService.floorChoices
                let index = choices.firstIndex(of: brightness.floor) ?? 0
                // The choices run from more visible to less, so "minus" walks
                // towards the darker end of the list.
                LitheStepper(
                    "%\(Int(brightness.floor * 100))",
                    canDecrement: index < choices.count - 1,
                    canIncrement: index > 0,
                    decrement: { brightness.setFloor(choices[min(index + 1, choices.count - 1)]) },
                    increment: { brightness.setFloor(choices[max(index - 1, 0)]) }
                )
            }
            LitheSettingRow(L10n.t("brightness.method")) {
                LitheCapsulePicker(
                    selection: Binding(get: { brightness.method }, set: { brightness.setMethod($0) }),
                    options: BrightnessService.Method.allCases.map {
                        .init($0, title: L10n.t("brightness.method.\($0.rawValue)"))
                    },
                    fills: false
                )
            }
            LitheSettingRow(L10n.t("brightness.reset")) {
                Text(HotkeyService.shared.label(for: .resetDimming))
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
                Button(L10n.t("brightness.lift")) { brightness.resetDimming() }
                    .litheButtonStyle()
                    .disabled(!brightness.isDimming)
            }
        }
    }
}

/// The brightness card: the level as a big number, the slider with its zones
/// named underneath, and whatever the note under it has to say.
private struct BrightnessCard: View {

    let screen: ScreenInfo
    private let brightness = BrightnessService.shared

    var body: some View {
        let range = brightness.range(for: screen)
        let level = brightness.level(for: screen) ?? 0
        LitheCard(L10n.t("ddc.brightness"), symbol: "sun.max.fill") {
            Text(brightness.label(for: screen))
                .font(LitheDesign.bigFont.monospacedDigit())
                .foregroundStyle(level > 100 ? LitheTone.warn.color : Color.primary)
                .contentTransition(.numericText())
        } content: {
            VStack(alignment: .leading, spacing: LitheDesign.s) {
                BrightnessSlider(screen: screen, showsChrome: false)
                if range.lowerBound < 0 || range.upperBound > 100 {
                    HStack {
                        if range.lowerBound < 0 { Text(L10n.t("brightness.section")) }
                        Spacer(minLength: LitheDesign.s)
                        if range.upperBound > 100 { Text(L10n.t("xdr.section")) }
                    }
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.tertiary)
                }
                Text(screen.isMain ? "\(screen.name) · \(L10n.t("display.badge.main"))" : screen.name)
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                BrightnessNote(screen: screen)
            }
            .padding(.vertical, LitheDesign.s)
            ScheduleRows(screen: screen)
        }
    }
}

// MARK: - Network

/// DNS and the DPI half on one page: both are about how this Mac reaches the
/// network, and neither is big enough to deserve the other's absence.
private struct NetworkPage: View {

    private let network = NetworkTools.shared

    var body: some View {
        LitheCardGrid {
            BypassStatusCard()
                .litheFullWidth()
            dns
            BypassCards()
        }
        .onAppear { network.refreshDNS() }
    }

    private var dns: some View {
        let selection = Binding(get: { network.dns }, set: { network.setDNS($0) })
        return LitheCard(L10n.t("dns"), symbol: "point.3.connected.trianglepath.dotted", footer: L10n.t("dns.help")) {
            VStack(alignment: .leading, spacing: LitheDesign.s) {
                // A capsule while the names fit, a menu once they do not.
                ViewThatFits(in: .horizontal) {
                    LitheCapsulePicker(
                        selection: selection,
                        options: NetworkTools.DNSChoice.allCases.map { .init($0, title: $0.label) },
                        fills: false
                    )
                    Picker("", selection: selection) {
                        ForEach(NetworkTools.DNSChoice.allCases) { Text($0.label).tag($0) }
                    }
                    .litheMenuPicker()
                }
                Text(network.dnsDetail)
                    .font(LitheDesign.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.vertical, LitheDesign.s)
        }
    }
}
