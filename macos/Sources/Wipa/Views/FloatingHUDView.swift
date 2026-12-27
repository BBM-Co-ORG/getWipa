import SwiftUI
import AppKit
import Combine

@MainActor
final class FloatingHUDController {
    static let shared = FloatingHUDController()

    private var panel: NSPanel?
    private var cancellable: AnyCancellable?

    private init() {}

    func startObserving() {
        cancellable = HUDStateStore.shared.$mode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in
                self?.updateVisibility(for: mode)
            }
    }

    private func updateVisibility(for mode: HUDMode) {
        guard SettingsStore.shared.settings.showFloatingHUD else {
            panel?.orderOut(nil)
            return
        }
        switch mode {
        case .idle:
            panel?.orderOut(nil)
        default:
            showPanel()
        }
    }

    private func showPanel() {
        if panel == nil {
            let hosting = NSHostingView(rootView: FloatingHUDView())
            hosting.frame = NSRect(x: 0, y: 0, width: 396, height: 68)

            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 396, height: 68),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.contentView = hosting
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.ignoresMouseEvents = false
            p.isMovableByWindowBackground = true
            self.panel = p
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first, let panel {
            let frame = screen.visibleFrame
            let x = frame.midX - (panel.frame.width / 2)
            let y = frame.minY + 34
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            panel.orderFrontRegardless()
        }
    }
}

struct FloatingHUDView: View {
    @ObservedObject var hudState = HUDStateStore.shared
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared

    var body: some View {
        HStack(spacing: 12) {
            statusEmblem

            VStack(alignment: .leading, spacing: 2) {
                Text(primaryTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xF1F5F9)))
                    .lineLimit(1)
                Text(secondarySubtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x9CA7BC)))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isRecordingMode {
                MiniWaveformView(level: hudState.level, tint: accentColor)
                    .frame(width: 40, height: 22)

                Button {
                    Task {
                        await WipaCoordinator.shared.cancelActiveVoiceRecording()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 26, height: 26)
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    }
                }
                .buttonStyle(.plain)
                .help(L10n.t("ยกเลิก (Esc)", "Cancel (Esc)"))

                Button {
                    Task {
                        if hudState.mode == .recordingDictation {
                            await WipaCoordinator.shared.finishDictationRecording()
                        } else if hudState.mode == .recordingAgent {
                            await WipaCoordinator.shared.finishAgentVoiceRecording()
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.24)))
                            .frame(width: 28, height: 28)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color(nsColor: NSColor(hex: 0xFB7185, alpha: 0.55)), lineWidth: 1)
                            )
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFB7185)))
                    }
                }
                .buttonStyle(.plain)
                .help(L10n.t("หยุดและประมวลผล", "Stop & Process"))
            } else if isProcessingMode {
                Button {
                    Task {
                        await WipaCoordinator.shared.cancelActiveProcessing()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 26, height: 26)
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    }
                }
                .buttonStyle(.plain)
                .help(L10n.t("ยกเลิกการประมวลผล (Esc)", "Cancel processing (Esc)"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(width: 390, height: 62)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
                LinearGradient(
                    colors: [Color.white.opacity(0.20), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            .clipShape(Capsule())
        )
        .overlay(
            Capsule()
                .strokeBorder(borderStyle, lineWidth: 1.35)
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.38), Color.clear, Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.9
                )
        )
    }

    private var isRecordingMode: Bool {
        hudState.mode == .recordingDictation || hudState.mode == .recordingAgent
    }

    private var isProcessingMode: Bool {
        if case .processing = hudState.mode { return true }
        return false
    }

    private var accentColor: Color {
        switch hudState.mode {
        case .recordingDictation:
            return coordinator.isVoiceCommandEditActive
                ? Color(nsColor: NSColor(hex: 0xA78BFA))
                : WipaTheme.prismCyan
        case .recordingAgent: return Color(nsColor: NSColor(hex: 0xFBBF24))
        case .processing: return Color(nsColor: NSColor(hex: 0xA78BFA))
        case .completed: return Color(nsColor: NSColor(hex: 0x34D399))
        case .error: return Color(nsColor: NSColor(hex: 0xFB7185))
        case .idle: return .gray
        }
    }

    private var borderStyle: AnyShapeStyle {
        switch hudState.mode {
        case .recordingDictation, .processing:
            return AnyShapeStyle(WipaTheme.prismGradient)
        default:
            return AnyShapeStyle(accentColor.opacity(0.75))
        }
    }

    @ViewBuilder
    private var statusEmblem: some View {
        switch hudState.mode {
        case .recordingDictation:
            if coordinator.isVoiceCommandEditActive {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [Color(nsColor: NSColor(hex: 0x8B5CF6)), Color(nsColor: NSColor(hex: 0x6366F1))], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 32, height: 32)
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
            } else {
                WipaLogoView(size: 32)
                    .shadow(color: WipaTheme.prismCyan.opacity(0.45), radius: 6)
            }
        case .recordingAgent:
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color(nsColor: NSColor(hex: 0xF59E0B)), Color(nsColor: NSColor(hex: 0xEA580C))], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 32, height: 32)
                Image(systemName: "cpu.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
        case .processing:
            ProgressView()
                .controlSize(.small)
                .tint(Color(nsColor: NSColor(hex: 0xA78BFA)))
                .frame(width: 32, height: 32)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0x34D399)))
                .frame(width: 32, height: 32)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0xFB7185)))
                .frame(width: 32, height: 32)
        case .idle:
            EmptyView()
        }
    }

    private var primaryTitle: String {
        switch hudState.mode {
        case .recordingDictation:
            let ctx = coordinator.activeDictationContext
            if coordinator.isVoiceCommandEditActive {
                return L10n.t("สั่งแก้ข้อความที่คลุม (\(ctx.selectedText.count) ตัวอักษร)", "Voice Edit Selection (\(ctx.selectedText.count) chars)")
            }
            let resolved = ctx.effectiveStyle(for: settingsStore.settings.dictationStyle)
            if !ctx.appName.isEmpty && ctx.appName != "Wipa" {
                return L10n.t("กำลังฟัง • \(ctx.appName) (\(resolved.shortName))", "Listening • \(ctx.appName) (\(resolved.shortName))")
            }
            return L10n.t("วิภากำลังฟัง (\(resolved.shortName))...", "Wipa Listening (\(resolved.shortName))...")
        case .recordingAgent: return L10n.t("ผู้ช่วยวิภากำลังฟังคำสั่ง...", "Wipa Assistant Listening...")
        case .processing(let msg): return msg
        case .completed(let msg): return msg
        case .error(let msg): return msg
        case .idle: return ""
        }
    }

    private var secondarySubtitle: String {
        if openThai.isStreaming && !openThai.liveTranscript.isEmpty {
            return openThai.liveTranscript
        }
        switch hudState.mode {
        case .recordingDictation:
            if coordinator.isVoiceCommandEditActive {
                return coordinator.activeDictationTriggerIsHold
                    ? L10n.t("พูดคำสั่งแก้ข้อความ แล้วปล่อย \(settingsStore.settings.holdToTalkKey.symbolLabel) • Esc ยกเลิก", "Speak edit instruction, release \(settingsStore.settings.holdToTalkKey.symbolLabel) • Esc Cancel")
                    : L10n.t("พูดคำสั่ง เช่น แปลอังกฤษ / ทำให้สุภาพ • Esc ยกเลิก", "Speak command e.g. translate / make polite • Esc Cancel")
            }
            if coordinator.activeDictationTriggerIsHold {
                return L10n.t("ปล่อย \(settingsStore.settings.holdToTalkKey.symbolLabel) เพื่อพิมพ์ทันที • Esc ยกเลิก", "Release \(settingsStore.settings.holdToTalkKey.symbolLabel) to paste • Esc Cancel")
            }
            if coordinator.activeDictationIsHandsFreeLocked {
                return L10n.t("ล็อกแฮนด์ฟรี — แตะ \(settingsStore.settings.holdToTalkKey.symbolLabel) เพื่อพิมพ์ • Esc ยกเลิก", "Hands-free locked — tap \(settingsStore.settings.holdToTalkKey.symbolLabel) to paste • Esc Cancel")
            }
            return L10n.t("กด \(settingsStore.settings.dictationHotkey.symbolLabel) พิมพ์ • Esc ยกเลิก", "Press \(settingsStore.settings.dictationHotkey.symbolLabel) to paste • Esc Cancel")
        case .recordingAgent: return L10n.t("กด \(settingsStore.settings.agentHotkey.symbolLabel) ส่งคำสั่ง • Esc ยกเลิก", "Press \(settingsStore.settings.agentHotkey.symbolLabel) to run • Esc Cancel")
        case .processing: return L10n.t("โหมด \(settingsStore.settings.provider.shortName)", "Mode: \(settingsStore.settings.provider.shortName)")
        case .completed: return L10n.t("พร้อมใช้งานต่อ", "Ready")
        case .error: return L10n.t("ตรวจสอบสิทธิ์หรือการตั้งค่าใน Wipa", "Check permissions or Settings in Wipa")
        case .idle: return ""
        }
    }
}

struct MiniWaveformView: View {
    let level: Float
    let tint: Color

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<6, id: \.self) { index in
                let factor = [0.45, 0.85, 1.0, 0.75, 0.95, 0.55][index]
                let barHeight = max(4, CGFloat(level) * 20 * factor)
                Capsule()
                    .fill(LinearGradient(colors: [tint, WipaTheme.prismViolet], startPoint: .top, endPoint: .bottom))
                    .frame(width: 3.5, height: barHeight)
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
    }
}
