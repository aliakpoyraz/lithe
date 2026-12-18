import SwiftUI
import UpkeepKit
import LitheUI

/// The repairs list: five things that each fix one real symptom.
///
/// Deliberately absent: `purge` and anything sold as "free up RAM". macOS
/// already manages memory, and forcing it empty only makes the next access come
/// from disk — the classic fake speed-up button.
///
/// Tasks needing an administrator are badged before they are run, and the
/// password never reaches Lithe: the AppleScript call raises the system's own
/// dialog. AppleScript error -128 means the person cancelled, which is not a
/// failure.

struct RepairsView: View {
    @ObservedObject private var service = Upkeep.optimize

    var body: some View {
        // Scrolls itself like the other three modes. Without it the page has no
        // height to size against: the split view measured the wrapped detail
        // texts at a sliver of width, the page grew to ~6000 pt and pushed the
        // whole window, sidebar included, off screen — it came out blank.
        ScrollView {
            list.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(service.tasks) { task in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: LitheDesign.s) {
                        Text(L10n.t("repair.\(task.rawValue)"))
                            .font(LitheDesign.bodyFont)
                        if task.needsAdmin {
                            LitheBadge(L10n.t("repair.admin"), tone: .warn)
                        }
                        Spacer(minLength: LitheDesign.xs)

                        if service.running?.id == task.id {
                            ProgressView().controlSize(.small)
                        } else if service.succeeded(task) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(LitheTone.ok.color)
                        } else {
                            Button(L10n.t("repair.run")) { service.run(task) }
                                .litheButtonStyle()
                                .disabled(service.running != nil)
                        }
                    }
                    Text(L10n.t("repair.\(task.rawValue).detail"))
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let error = service.failure(task) {
                        Text(error)
                            .font(LitheDesign.captionFont)
                            .foregroundStyle(LitheTone.warn.color)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, LitheDesign.m)
                if task.id != service.tasks.last?.id { Divider() }
            }
        }
    }
}
