import SwiftUI

extension SettingsView {
    // MARK: - Tab 1: General (Overview Readiness + Appearance / Language / Glass)

    var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            SimpleSettingsPresetView(
                draft: $draft,
                showAdvancedRouting: $showAdvancedRouting,
                hasUnsavedChanges: hasUnsavedPreset,
                preferredCloudOrCLIProvider: preferredPresetCloudProvider,
                showAdvancedToggle: false,
                onSave: savePresetChanges,
                onRevert: revertPresetChanges,
                onOpenAdvancedTab: {
                    showAdvancedRouting = true
                    store.openSettings(tab: .aiModels, aiSubTab: .llm)
                }
            )

            settingsCard(title: L10n.t("ภาพรวมความพร้อมระบบ", "System Readiness Overview"), icon: "checkmark.shield.fill") {
                let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    let aiIssue = WipaReadinessService.shared.aiConfigIssue
                    readinessTile(
                        title: L10n.t("ตัวประมวลผล AI", "AI Provider"),
                        value: store.settings.provider.shortName,
                        isOK: aiIssue == nil,
                        note: aiIssue == nil
                            ? (store.settings.provider == .onDevice
                               ? L10n.t("ออฟไลน์ (Voice Edit/แปล ต้องเลือก AI)", "Offline (Voice Edit/Translate need AI)")
                               : L10n.t("พร้อมใช้งาน", "Ready"))
                            : L10n.t("ตั้งค่ายังไม่ครบ", "Needs setup")
                    ) {
                        store.openSettings(tab: .aiModels, aiSubTab: .llm)
                    }

                    let asrOK = store.settings.asrEngine != .openThaiStreaming || openThai.serverReachable
                    readinessTile(
                        title: L10n.t("ถอดเสียง (ASR)", "Speech (ASR)"),
                        value: openThai.serverReachable ? "OpenThai 2.0" : "Apple Speech",
                        isOK: asrOK,
                        note: openThai.serverReachable
                            ? (openThai.diarizationReady ? L10n.t("Streaming + แยกผู้พูดพร้อม", "Streaming + Diarization ready") : L10n.t("Streaming พร้อม", "Streaming ready"))
                            : L10n.t("ใช้ Apple Speech ออฟไลน์", "Apple Speech fallback")
                    ) {
                        store.openSettings(tab: .aiModels, aiSubTab: .asr)
                    }

                    let ocrOK = store.settings.slideOCREngine != .openThaiOCR || slideOCR.isServerReachable
                    readinessTile(
                        title: L10n.t("อ่านสไลด์ (OCR)", "Slide OCR"),
                        value: slideOCR.isServerReachable && !slideOCR.availableOCRModels.isEmpty ? "OpenThai OCR" : "Apple Vision",
                        isOK: ocrOK,
                        note: ocrOK ? L10n.t("พร้อมอ่านไทย–อังกฤษ", "Thai & English ready") : L10n.t("OCR Server ยังไม่พร้อม", "OCR server offline")
                    ) {
                        store.openSettings(tab: .aiModels, aiSubTab: .ocr)
                    }

                    let permsOK = recorder.microphoneAuthorized && systemCapture.isScreenCaptureAuthorized
                    readinessTile(
                        title: L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"),
                        value: permsOK ? L10n.t("ครบถ้วน", "All Ready") : L10n.t("ต้องเปิดเพิ่ม", "Action Needed"),
                        isOK: permsOK,
                        note: hotkeys.isAccessibilityTrusted
                            ? L10n.t("Mic / Screen / Auto-Paste พร้อม", "Mic / Screen / Auto-Paste ready")
                            : L10n.t("เปิด Accessibility เพิ่มเพื่อ Auto-Paste", "Enable Accessibility for Auto-Paste")
                    ) {
                        store.openSettings(tab: .permissionsHotkeys)
                    }
                }
            }

            // Appearance, Language & Liquid Glass Finish
            settingsCard(title: L10n.t("ภาษา ธีมสี & ผิวกระจก", "Language, Appearance & Liquid Glass"), icon: store.settings.appearance.icon) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.t("ภาษาของแอปและเมนู", "App & Menu Language"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ภาษาของแอป", "App Language"), selection: $store.settings.appLanguage) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        if L10n.needsRestartForSystemMenus {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                    .foregroundStyle(WipaTheme.dictationInk)
                                Text(L10n.t(
                                    "รีสตาร์ท Wipa เพื่อให้เมนูระบบ macOS (แก้ไข/หน้าต่าง/เกี่ยวกับ) เปลี่ยนเป็นภาษาไทยครบ 100%",
                                    "Restart Wipa so all macOS system menus (Edit / Window / About) match English 100%."
                                ))
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.textSecondary)
                                Spacer()
                                Button(L10n.t("รีสตาร์ทตอนนี้", "Restart Now")) {
                                    L10n.relaunchApp()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(WipaTheme.prismCobalt)
                                .controlSize(.mini)
                            }
                            .padding(8)
                            .background(WipaTheme.dictationSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.t("ธีมสี", "Appearance"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ธีมสี", "Appearance"), selection: $store.settings.appearance) {
                            ForEach(AppAppearance.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.t("ผิวกระจก", "Glass Finish"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ผิวกระจก", "Glass Finish"), selection: $store.settings.glassFinish) {
                            ForEach(GlassFinish.allCases) { finish in
                                Text(finish.displayName).tag(finish)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Text(L10n.t(
                        "สลับภาษาไทย-อังกฤษได้ทันทีทั้งเมนูด้านบนและหน้าจอแอป และเลือกความใสของกระจก Liquid Glass ได้ 3 ระดับ",
                        "Switch Thai & English live across both the macOS Menu Bar and app interface, and pick from 3 Liquid Glass finishes."
                    ))
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                }
            }
        }
    }

    private func readinessTile(title: String, value: String, isOK: Bool, note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isOK ? WipaTheme.statusReady : WipaTheme.agentIcon)
                        .frame(width: 7, height: 7)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WipaTheme.textTertiary)
                }
                Text(value)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .lineLimit(1)
                Text(note)
                    .font(.system(size: 10.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WipaTheme.subtle)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
