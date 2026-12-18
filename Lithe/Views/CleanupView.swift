import SwiftUI
import UpkeepKit
import LitheUI

/// Deep clean: what can go, grouped by what kind of thing it is.
///
/// Nothing is removed without a tick, and the ticks that arrive pre-set are only
/// on things the machine rebuilds by itself — caches, logs, derived data.
/// Installers, device support and build output are listed unticked: they are
/// regenerable in theory and expensive in practice, so that call is the reader's.
struct CleanupView: View {

    @ObservedObject private var service = Upkeep.cleanup
    @State private var confirming = false
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            header

            if service.isScanning {
                VStack(alignment: .leading, spacing: LitheDesign.xs) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("upkeep.clean.scanning"))
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if service.items.isEmpty {
                Text(L10n.t("upkeep.clean.hint"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                list
            }

            footer
        }
        .litheConfirmation(
            isPresented: $confirming,
            title: L10n.t("upkeep.clean.confirm",
                          service.checkedCount,
                          Upkeep.bytes(service.checkedSize)),
            message: L10n.t(service.checked.contains("\(NSHomeDirectory())/.Trash")
                            ? "upkeep.clean.explain.trash"
                            : "upkeep.trash.explain"),
            symbol: "sparkles",
            confirm: L10n.t("upkeep.trash.action"),
            cancel: L10n.t("cancel")
        ) {
            service.clean()
        }
    }

    private var header: some View {
        HStack {
            Button(service.isScanning
                   ? L10n.t("upkeep.clean.scanning")
                   : L10n.t("upkeep.clean.scan")) {
                service.scan()
            }
            .litheButtonStyle(prominent: true)
            .disabled(service.isScanning)

            Spacer()

            if let result = service.lastResult {
                Label(result, systemImage: "checkmark.circle.fill")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.ok.color)
            }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(service.categories, id: \.rawValue) { category in
                    categorySection(category)
                    Divider()
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func categorySection(_ category: CleanupItem.Category) -> some View {
        let items = service.items(in: category)
        let total = items.reduce(UInt64(0)) { $0 &+ $1.size }
        let isOpen = expanded.contains(category.rawValue)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: LitheDesign.s) {
                Button {
                    if isOpen { expanded.remove(category.rawValue) }
                    else { expanded.insert(category.rawValue) }
                } label: {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Button {
                    service.toggleCategory(category)
                } label: {
                    Text(L10n.t("upkeep.cat.\(category.rawValue)"))
                        .font(LitheDesign.headingFont)
                }
                .buttonStyle(.plain)

                Text("\(items.count)")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.tertiary)

                Spacer()
                Text(Upkeep.bytes(total))
                    .font(LitheDesign.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: LitheDesign.navRowHeight)

            if isOpen {
                ForEach(items) { item in
                    HStack(spacing: LitheDesign.s) {
                        Toggle("", isOn: Binding(
                            get: { service.checked.contains(item.path) },
                            set: { _ in service.toggle(item) }
                        ))
                        .labelsHidden()

                        Text(category == .trash
                             ? L10n.t("upkeep.cat.trash")
                             : item.displayName)
                            .font(LitheDesign.bodyFont)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer(minLength: LitheDesign.xs)
                        Text(Upkeep.bytes(item.size))
                            .font(LitheDesign.captionFont.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.leading, LitheDesign.xl)
                    .padding(.vertical, LitheDesign.xs / 2)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text(L10n.t("upkeep.clean.selected",
                        service.checkedCount,
                        Upkeep.bytes(service.checkedSize)))
                .font(LitheDesign.captionFont)
                .foregroundStyle(.secondary)
            Spacer()
            if let error = service.lastError {
                Text(error)
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.warn.color)
            }
            Button(L10n.t("upkeep.clean.action")) { confirming = true }
                .controlSize(.regular)
                .litheButtonStyle(prominent: true)
                .disabled(service.checkedCount == 0)
        }
    }
}
