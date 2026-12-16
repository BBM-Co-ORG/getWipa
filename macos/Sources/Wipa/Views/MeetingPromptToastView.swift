import SwiftUI
import AppKit

@MainActor
final class MeetingPromptToastController {
    static let shared = MeetingPromptToastController()

    private var panel: NSPanel?
    private var autoHideTask: Task<Void, Never>?

    private let panelWidth: CGFloat = 372
    private let panelHeight: CGFloat = 132

    private init() {}

    func show(context: DetectedMeetingContext) {
        autoHideTask?.cancel()

        let hosting = NSHostingView(rootView: MeetingPromptToastView(context: context))
        hosting.frame = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.ignoresMouseEvents = false
            p.isMovableByWindowBackground = true
            self.panel = p
        }

        guard let panel else { return }
        panel.contentView = hosting

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.maxX - panelWidth - 18
            let y = visible.maxY - panelHeight - 18
            panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: panelHeight), display: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        // Auto-hide after 25s if user ignores it (with session cooldown)
        autoHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard !Task.isCancelled else { return }
            MeetingDetectionService.shared.dismissPrompt(rememberCooldown: true)
        }
    }

    func hide() {
        autoHideTask?.cancel()
        autoHideTask = nil
        panel?.orderOut(nil)
    }
}

struct MeetingPromptToastView: View {
    let context: DetectedMeetingContext

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color(nsColor: NSColor(hex: 0x38BDF8, alpha: 0.18)))
                        .frame(width: 34, height: 34)
                    Image(systemName: "waveform.badge.mic")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x38BDF8)))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("ตรวจพบการประชุมบน \(context.appName)", "Meeting detected on \(context.appName)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                        .lineLimit(1)

                    Text(L10n.t("เริ่มอัดเสียงแบบไร้บอทเลยไหม?", "Start bot-free recording now?"))
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    MeetingDetectionService.shared.dismissPrompt(rememberCooldown: true)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("ปิดการแจ้งเตือนนี้", "Dismiss"))
            }

            HStack(spacing: 8) {
                Button {
                    MeetingDetectionService.shared.acceptAndStartRecording(source: .micAndSystem)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "record.circle.fill")
                            .font(.system(size: 11.5))
                        Text(L10n.t("เริ่มอัด (ไมค์+ในเครื่อง)", "Record (Mic + System)"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .background(
                        LinearGradient(
                            colors: [
                                Color(nsColor: NSColor(hex: 0x0EA5E9)),
                                Color(nsColor: NSColor(hex: 0x6366F1))
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button {
                    MeetingDetectionService.shared.ignoreApp(context)
                } label: {
                    Text(L10n.t("ไม่เตือนแอปนี้", "Ignore App"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: NSColor(hex: 0x0B101E, alpha: 0.94)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.9)
        )
        .environment(\.colorScheme, .dark)
        .padding(4)
    }
}
