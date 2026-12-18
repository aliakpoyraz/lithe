import AppKit
import SwiftUI
import UpkeepKit
import LitheUI

/// Uninstalling: pick an app, see everything it leaves behind, confirm.
///
/// The leftover list is the whole point of the screen, so it is shown before
/// anything can be removed rather than summarised as a count. People say yes to
/// "remove 14 items" without reading; they read a list with their own files in it.
struct UninstallView: View {

    @ObservedObject private var service = Upkeep.uninstall
    @State private var query = ""
    @State private var confirming = false

    var body: some View {
        HStack(alignment: .top, spacing: LitheDesign.m) {
            appList
            Divider()
            detail
        }
        .onAppear { if service.apps.isEmpty { service.loadApps() } }
        .litheConfirmation(
            isPresented: $confirming,
            title: L10n.t("upkeep.uninstall.confirm", service.selected?.name ?? ""),
            message: L10n.t("upkeep.uninstall.explain",
                            service.checkedCount,
                            Upkeep.bytes(service.checkedSize)),
            confirm: L10n.t("upkeep.trash.action"),
            cancel: L10n.t("cancel")
        ) {
            service.uninstall()
        }
    }

    // MARK: App list

    private var appList: some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            HStack(spacing: LitheDesign.xs) {
                Image(systemName: "magnifyingglass")
                    .font(LitheDesign.symbolFont)
                    .foregroundStyle(.secondary)
                TextField(L10n.t("upkeep.uninstall.search"), text: $query)
                    .textFieldStyle(.plain)
                    .font(LitheDesign.bodyFont)
            }
            .padding(.horizontal, LitheDesign.m)
            .frame(height: LitheDesign.fieldHeight)
            .background(LitheDesign.wash, in: Capsule())

            if service.isLoading {
                ProgressView().controlSize(.small)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                    ForEach(filtered) { app in
                        Button {
                            service.select(app)
                        } label: {
                            HStack(spacing: LitheDesign.s) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                    .resizable()
                                    .frame(width: LitheDesign.appIconSize, height: LitheDesign.appIconSize)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(app.name)
                                        .font(LitheDesign.bodyFont)
                                        .lineLimit(1)
                                    if app.isRunning {
                                        Text(L10n.t("upkeep.uninstall.running"))
                                            .font(LitheDesign.captionFont)
                                            .foregroundStyle(LitheTone.warn.color)
                                    }
                                }
                                Spacer(minLength: LitheDesign.xs)
                                Text(Upkeep.bytes(app.size))
                                    .font(LitheDesign.captionFont.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, LitheDesign.xs)
                            .padding(.horizontal, LitheDesign.s)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background {
                            if service.selected?.path == app.path {
                                RoundedRectangle(cornerRadius: LitheDesign.tileRadius, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.16))
                            }
                        }
                    }
                }
            }
        }
        .frame(width: LitheDesign.sidebarWidth)
    }

    private var filtered: [InstalledApp] {
        guard !query.isEmpty else { return service.apps }
        return service.apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let app = service.selected {
            VStack(alignment: .leading, spacing: LitheDesign.s) {
                HStack(spacing: LitheDesign.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable()
                        .frame(width: LitheDesign.bubbleSize, height: LitheDesign.bubbleSize)
                    VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                        Text(app.name).font(LitheDesign.titleFont)
                        Text(app.bundleID)
                            .font(LitheDesign.captionFont)
                            .foregroundStyle(.secondary)
                    }
                }

                if service.leftovers.isEmpty {
                    ProgressView().controlSize(.small)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(service.leftovers) { leftover in
                                leftoverRow(leftover)
                                Divider()
                            }
                        }
                    }
                }

                Divider()
                HStack {
                    Text(L10n.t("upkeep.uninstall.selected",
                                service.checkedCount,
                                Upkeep.bytes(service.checkedSize)))
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t("upkeep.uninstall.action")) { confirming = true }
                        .litheButtonStyle(prominent: true)
                        .disabled(service.checkedCount == 0 || app.isRunning)
                }
                if let error = service.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(LitheTone.warn.color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            VStack {
                if let result = service.lastResult {
                    Label(result, systemImage: "checkmark.circle.fill")
                        .font(LitheDesign.bodyFont)
                        .foregroundStyle(LitheTone.ok.color)
                }
                Text(L10n.t("upkeep.uninstall.hint"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func leftoverRow(_ leftover: Leftover) -> some View {
        HStack(spacing: LitheDesign.s) {
            Toggle("", isOn: Binding(
                get: { service.checked.contains(leftover.path) },
                set: { _ in service.toggle(leftover) }
            ))
            .labelsHidden()
            .disabled(!leftover.isRemovable)

            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.t("upkeep.kind.\(leftover.kind.rawValue)"))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                Text(leftover.path)
                    .font(LitheDesign.bodyFont)
                    .lineLimit(1)
                    .truncationMode(.head)
                    // A path outside the home folder needs an administrator, so
                    // it is shown for the record and cannot be selected.
                    .foregroundStyle(leftover.isRemovable ? .primary : .secondary)
            }
            Spacer(minLength: LitheDesign.xs)
            Text(Upkeep.bytes(leftover.size))
                .font(LitheDesign.captionFont.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, LitheDesign.xs)
    }
}
