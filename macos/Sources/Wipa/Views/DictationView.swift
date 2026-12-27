import SwiftUI
import AppKit

/// Top-level Dictation workspace hosting independent Command and History surfaces (Phase 2.1).
struct DictationView: View {
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var dictationHistory = DictationHistoryStore.shared
    @ObservedObject var dictationRunner = DictationRunner.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.wipaIsCompactWindow) private var isCompactWindow
    @Environment(\.wipaIsNarrowContent) private var isNarrowContent

    enum DictationSurfaceMode: String, CaseIterable, Identifiable {
        case command
        case history
        var id: String { rawValue }
    }

    let isPopoutWindow: Bool
    @State private var surfaceMode: DictationSurfaceMode

    init(initialSurface: DictationSurfaceMode = .command, isPopoutWindow: Bool = false) {
        self.isPopoutWindow = isPopoutWindow
        _surfaceMode = State(initialValue: initialSurface)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isCompactWindow || isPopoutWindow {
                headerBar
                Divider()
            }

            Group {
                if isPopoutWindow {
                    switch surfaceMode {
                    case .command:
                        DictationCommandView(isCompact: true)
                    case .history:
                        DictationHistoryView()
                    }
                } else {
                    VStack(spacing: 0) {
                        DictationCommandView(isCompact: isNarrowContent, isUnifiedStrip: true)
                        Divider()
                        DictationHistoryView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.clear)
    }

    private var headerBar: some View {
        let compactHeader = isPopoutWindow || isCompactWindow
        return HStack(alignment: .center, spacing: compactHeader ? 8 : 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(isPopoutWindow
                         ? (surfaceMode == .command
                            ? L10n.t("พิมพ์เสียงทันที", "Quick Dictate")
                            : L10n.t("ประวัติการพิมพ์ด้วยเสียง", "Dictation History"))
                         : (isCompactWindow
                            ? L10n.t("พิมพ์เสียง", "Dictate")
                            : L10n.t("พิมพ์เสียงทันที", "Quick Dictate")))
                        .font(.system(size: compactHeader ? 15.5 : 22, weight: .semibold))
                        .kerning(-0.25)
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textPrimary)

                    if dictationRunner.isRecordingActive {
                        WipaPillBadge(
                            text: L10n.t("กำลังฟัง...", "Listening..."),
                            icon: "waveform",
                            ink: WipaTheme.statusRecording,
                            tint: WipaTheme.statusRecordingSoft
                        )
                    } else if dictationRunner.isBusy {
                        WipaPillBadge(
                            text: L10n.t("กำลังเกลาคำ...", "Polishing..."),
                            icon: "sparkles",
                            ink: WipaTheme.dictationInk,
                            tint: WipaTheme.dictationSoft
                        )
                    }
                }
                if !compactHeader {
                    Text(L10n.t(
                        "กด \(settingsStore.settings.dictationHotkey.symbolLabel) หรือกดค้าง \(settingsStore.settings.holdToTalkKey.symbolLabel) จากแอปใดก็ได้บน macOS",
                        "Press \(settingsStore.settings.dictationHotkey.symbolLabel) or hold \(settingsStore.settings.holdToTalkKey.symbolLabel) in any macOS app."
                    ))
                    .font(.system(size: 12.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            if !isPopoutWindow && !isCompactWindow {
                Button {
                    openWindow(id: "dictation-command")
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("เปิดหน้าต่างพิมพ์เสียงขนาดเล็กแยกอิสระ (Pop-out)", "Pop out Mini Quick Dictate in a separate window"))
            }
        }
        .padding(.horizontal, compactHeader ? 14 : 24)
        .padding(.vertical, compactHeader ? 9 : 16)
        .background(Color.clear)
    }
}

struct WaveformStrip: View {
    let samples: [Float]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 3) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, value in
                    Capsule()
                        .fill(tint.gradient)
                        .frame(
                            width: max(3, (geo.size.width / CGFloat(max(samples.count, 1))) - 3),
                            height: max(4, CGFloat(value) * geo.size.height)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
