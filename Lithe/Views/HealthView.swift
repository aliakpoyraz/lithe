import AppKit
import SwiftUI
import LitheUI

/// The page someone opens when something is wrong: every row maps to a Lithe
/// feature that can fail silently — a permission never granted, a monitor link
/// that quietly dropped to 4:2:2, a shortcut another app took — and carries the
/// button that fixes it. What needs attention is listed first.
struct HealthView: View {

    private let health = HealthService.shared
    @State private var ticker: Timer?

    var body: some View {
        LitheCardGrid {
            if !attention.isEmpty {
                LitheCard(L10n.t("health.section.attention"), symbol: "exclamationmark.triangle.fill") {
                    ForEach(attention) { row($0) }
                }
                .litheFullWidth()
            }
            LitheCard(L10n.t("health.section.fine"), symbol: "checkmark.seal.fill") {
                LitheIconButton(systemName: "arrow.clockwise", help: L10n.t("header.rescan")) { health.refresh() }
            } content: {
                ForEach(fine) { row($0) }
            }
            .litheFullWidth()
            ReportCard()
                .litheFullWidth()
        }
        .onAppear {
            health.refresh()
            // Permissions are granted in another app; without a poll the page
            // keeps claiming a permission is missing after it was just given.
            ticker = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                Task { @MainActor in health.refresh() }
            }
        }
        .onDisappear {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private var attention: [HealthService.Check] {
        health.checks.filter { $0.level == .problem || $0.level == .warning }
    }

    private var fine: [HealthService.Check] {
        health.checks.filter { $0.level == .ok || $0.level == .info }
    }

    private func row(_ check: HealthService.Check) -> some View {
        HStack(alignment: .top, spacing: LitheDesign.m) {
            Image(systemName: icon(check.level))
                .font(LitheDesign.symbolFont)
                .foregroundStyle(tone(check.level).color)
                .frame(width: LitheDesign.iconColumn)

            VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                Text(check.title)
                    .font(LitheDesign.bodyFont)
                Text(check.detail).litheFootnote()
                if check.showsAccessSteps {
                    AccessSteps().padding(.top, LitheDesign.xs)
                }
            }

            Spacer(minLength: LitheDesign.s)

            if let fixTitle = check.fixTitle, let fix = check.fix {
                Button(fixTitle, action: fix)
                    .litheButtonStyle()
            }
        }
        .padding(.vertical, LitheDesign.s)
    }

    private func icon(_ level: HealthService.Level) -> String {
        switch level {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .problem: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func tone(_ level: HealthService.Level) -> LitheTone {
        switch level {
        case .ok: return .ok
        case .warning: return .warn
        case .problem: return .bad
        case .info: return .neutral
        }
    }
}

/// Something is wrong and none of the rows above says why: the state of this
/// Mac as text, and the place to send it.
private struct ReportCard: View {

    @State private var message: String?
    @State private var isBusy = false

    var body: some View {
        LitheCard(L10n.t("report.title"), symbol: "ladybug", footer: L10n.t("report.help")) {
            HStack(spacing: LitheDesign.s) {
                Button(L10n.t("report.issue")) {
                    run(L10n.t("report.issue.done")) { await IssueReport.openIssue() }
                }
                .litheButtonStyle(prominent: true)
                Button(L10n.t("report.copy")) {
                    run(L10n.t("report.copy.done")) { await IssueReport.copy() }
                }
                .litheButtonStyle()
                if isBusy { ProgressView().controlSize(.small) }
                if let message { Text(message).litheFootnote() }
                Spacer(minLength: 0)
            }
            .disabled(isBusy)
            .padding(.vertical, LitheDesign.s)
        }
    }

    /// Asking a monitor takes a moment, and one that does not answer takes
    /// longer.
    private func run(_ done: String, _ work: @escaping () async -> Void) {
        isBusy = true
        message = nil
        Task {
            await work()
            isBusy = false
            message = done
        }
    }
}
