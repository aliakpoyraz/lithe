import AppKit
import SwiftUI
import UpkeepKit
import LitheUI

/// The size tree, one directory at a time.
///
/// Not a treemap. A treemap looks impressive and is hard to act on: the reader
/// has to hunt for the rectangle, and rectangles under a few percent are
/// unclickable. A sorted list with a proportional bar answers "what is big and
/// where is it" in one read, and every row is a target.
struct DiskAnalysisView: View {

    @ObservedObject private var disk = Upkeep.disk
    @State private var pendingTrash: DiskNode?

    var body: some View {
        VStack(alignment: .leading, spacing: LitheDesign.s) {
            controls

            if disk.isScanning {
                scanning
            } else if disk.root == nil {
                Text(L10n.t("upkeep.disk.hint"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                trail
                rows
            }

            if let error = disk.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(LitheTone.warn.color)
            }
        }
        // Says where the files go, because "delete" and "move to Trash" are
        // different promises and only one of them can be taken back.
        .litheConfirmation(
            isPresented: Binding(get: { pendingTrash != nil },
                                 set: { if !$0 { pendingTrash = nil } }),
            title: L10n.t("upkeep.trash.confirm", pendingTrash?.name ?? ""),
            message: L10n.t("upkeep.trash.explain"),
            confirm: L10n.t("upkeep.trash.action"),
            cancel: L10n.t("cancel")
        ) {
            if let node = pendingTrash { disk.trash(node) }
            pendingTrash = nil
        }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: LitheDesign.s) {
            Button(disk.isScanning ? L10n.t("upkeep.disk.scanning") : L10n.t("upkeep.disk.scan")) {
                disk.start()
            }
            .disabled(disk.isScanning)
            .litheButtonStyle(prominent: true)

            if disk.isScanning {
                Button(L10n.t("cancel")) { disk.cancel() }
                    .litheButtonStyle()
            }
            Spacer()
            if let root = disk.root {
                Text(L10n.t("upkeep.disk.total",
                            Upkeep.bytes(root.size),
                            root.fileCount))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var scanning: some View {
        VStack(alignment: .leading, spacing: LitheDesign.xs) {
            ProgressView()
                .controlSize(.small)
            Text(L10n.t("upkeep.disk.progress",
                        disk.progress.scannedFiles,
                        Upkeep.bytes(disk.progress.scannedBytes)))
                .font(LitheDesign.bodyFont)
            Text(disk.progress.currentPath)
                .font(LitheDesign.captionFont)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Trail

    private var trail: some View {
        HStack(spacing: LitheDesign.xs) {
            ForEach(Array(disk.trail.enumerated()), id: \.offset) { index, node in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(.tertiary)
                }
                Button(node.name) { disk.jump(to: index) }
                    .buttonStyle(.plain)
                    .font(LitheDesign.smallFont)
                    .litheChip()
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Rows

    private var rows: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(disk.rows(), id: \.path) { node in
                    DiskRow(node: node,
                            share: disk.share(of: node),
                            open: { disk.open(node) },
                            reveal: { NSWorkspace.shared.selectFile(node.path, inFileViewerRootedAtPath: "") },
                            trash: { pendingTrash = node })
                    Divider()
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct DiskRow: View {
    let node: DiskNode
    let share: Double
    let open: () -> Void
    let reveal: () -> Void
    let trash: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: LitheDesign.m) {
            Image(systemName: node.isDirectory ? "folder.fill" : "doc")
                .font(LitheDesign.symbolFont)
                .foregroundStyle(node.isDirectory ? Color.accentColor : .secondary)
                .frame(width: LitheDesign.iconColumn)

            VStack(alignment: .leading, spacing: LitheDesign.xs) {
                HStack(spacing: LitheDesign.s) {
                    Text(node.name)
                        .font(LitheDesign.bodyFont)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: LitheDesign.s)
                    Text("\(Int((share * 100).rounded()))%")
                        .font(LitheDesign.captionFont.monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Text(Upkeep.bytes(node.size))
                        .font(LitheDesign.smallFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: LitheDesign.stepperValueWidth + LitheDesign.m, alignment: .trailing)
                }
                // The bar is the row's length at a glance: the eye reads
                // length faster than it reads numbers.
                ProportionBar(fraction: share)
            }

            HStack(spacing: LitheDesign.xs) {
                LitheIconButton(systemName: "magnifyingglass", help: L10n.t("upkeep.reveal"), action: reveal)
                LitheIconButton(systemName: "trash", help: L10n.t("upkeep.trash.action"), action: trash)
            }
            .opacity(hovering ? 1 : 0)
        }
        .padding(.vertical, LitheDesign.s)
        .padding(.horizontal, LitheDesign.xs)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: open)
    }
}
