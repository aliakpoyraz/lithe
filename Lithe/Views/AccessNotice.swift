import SwiftUI
import LitheUI

/// Says that a feature is waiting for permission, and exactly where to give it.
/// The page in System Settings has had three names, so the steps come from
/// `AccessPane` rather than being written here.
struct AccessNotice: View {

    private let access = AccessibilityAccess.shared
    private let pane = AccessPane.current

    var body: some View {
        if !access.isGranted {
            VStack(alignment: .leading, spacing: LitheDesign.s) {
                Label(L10n.t(titleKey, pane.name), systemImage: "exclamationmark.triangle.fill")
                    .font(LitheDesign.headingFont)
                    .foregroundStyle(LitheTone.warn.color)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L10n.t(access.grant == .partial ? "access.partial.body" : "access.missing.body")).litheFootnote()
                AccessSteps()
                HStack(spacing: LitheDesign.s) {
                    Button(L10n.t("scroll.permission.grant")) { access.request() }
                        .litheButtonStyle(prominent: true)
                    Button(L10n.t("scroll.permission.open")) { access.openSettings() }
                        .litheButtonStyle()
                }
            }
            .padding(.vertical, LitheDesign.s)
        }
    }

    private var titleKey: String {
        access.grant == .partial ? "access.partial.title" : "access.missing.title"
    }
}

/// The numbered steps on their own, for the pages that already say what is
/// missing.
struct AccessSteps: View {

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.xs) {
            ForEach(Array(AccessPane.current.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: LitheDesign.s) {
                    Text("\(index + 1).")
                        .font(LitheDesign.captionFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(step).litheFootnote()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
