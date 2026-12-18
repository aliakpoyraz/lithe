import AppKit
import SwiftUI
import LitheUI

/// The shortcut list: one row per action, each row a recorder.
struct HotkeysView: View {

    private let hotkeys = HotkeyService.shared

    var body: some View {
        ForEach(HotkeyService.Action.allCases) { action in
            HotkeyRow(action: action)
        }
    }
}

private struct HotkeyRow: View {
    let action: HotkeyService.Action

    private let hotkeys = HotkeyService.shared
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: LitheDesign.s) {
            VStack(alignment: .leading, spacing: LitheDesign.xs / 2) {
                Text(L10n.t(action.titleKey))
                    .font(LitheDesign.bodyFont)
                if let problem = hotkeys.problems[action] {
                    Text(problemText(problem))
                        .font(LitheDesign.captionFont)
                        .foregroundStyle(LitheTone.warn.color)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: LitheDesign.s)

            Button {
                isRecording ? stopRecording() : startRecording()
            } label: {
                Text(isRecording ? L10n.t("hotkey.recording") : hotkeys.label(for: action))
                    .font(LitheDesign.bodyFont)
                    .frame(minWidth: LitheDesign.stepperValueWidth + LitheDesign.m)
                    .padding(.horizontal, LitheDesign.s)
                    .padding(.vertical, LitheDesign.xs)
                    .background(
                        isRecording ? AnyShapeStyle(Color.accentColor.opacity(0.22)) : AnyShapeStyle(LitheDesign.wash),
                        in: RoundedRectangle(cornerRadius: LitheDesign.controlRadius, style: .continuous)
                    )
                    .overlay {
                        if isRecording {
                            RoundedRectangle(cornerRadius: LitheDesign.controlRadius, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 1)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(L10n.t("hotkey.record.help"))

            Button {
                stopRecording()
                hotkeys.setBinding(nil, for: action)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help(L10n.t("hotkey.disable"))
            .disabled(hotkeys.binding(for: action) == nil)

            Button {
                stopRecording()
                hotkeys.resetBinding(for: action)
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help(L10n.t("hotkey.reset"))
            .disabled(hotkeys.isDefault(action))
        }
        .frame(minHeight: LitheDesign.rowHeight)
        .onDisappear(perform: stopRecording)
    }

    private func problemText(_ problem: HotkeyService.Problem) -> String {
        switch problem {
        case .taken:
            return L10n.t("hotkey.problem.taken")
        case .duplicate(let other):
            return L10n.t("hotkey.problem.duplicate", L10n.t(other.titleKey))
        }
    }

    /// A local monitor is enough: the panel is key while it is open, so the
    /// keystroke is ours to swallow. Returning nil keeps it from also reaching
    /// the text field behind the popover.
    private func startRecording() {
        guard monitor == nil else { return }
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {  // Escape cancels rather than binding.
                stopRecording()
                return nil
            }
            if let binding = HotkeyService.Binding(event: event) {
                hotkeys.setBinding(binding, for: action)
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }
}
