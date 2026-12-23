import SwiftUI

extension SettingsView {
    // MARK: - Tab 1: General (Overview Readiness + Appearance / Language / Glass)

    var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            collapsiblePresetBar

            if showPresetPicker {
                SimpleSettingsPresetView(
                    draft: $draft,
                    showAdvancedRouting: $showAdvancedRouting,
                    hasUnsavedChanges: isPresetStaged && hasUnsavedPreset,
                    preferredCloudOrCLIProvider: preferredPresetCloudProvider,
                    showAdvancedToggle: false,
                    showSaveBar: false,
                    onSave: saveAllAIModelChanges,
                    onRevert: revertAllAIModelChanges,
                    onSelectPreset: { isPresetStaged = true },
                    onOpenAdvancedTab: {
                        showAdvancedRouting = true
                        store.openSettings(tab: .aiModels, aiSubTab: .llm)
                    }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            settingsCard(title: L10n.t("สถานะความพร้อมระบบ & ตัวช่วยตั้งค่า", "System Readiness & Setup"), icon: "checkmark.shield.fill") {
                let aiReadyCount = [isDraftASRReady, isDraftLLMReady, isDraftOCRReady].filter { $0 }.count
                let aiAllOK = aiReadyCount == 3
                let permsOK = recorder.microphoneAuthorized && systemCapture.isScreenCaptureAuthorized

                HStack(spacing: 12) {
                    Button {
                        store.openSettings(tab: .aiModels)
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(aiAllOK ? WipaTheme.statusReady : WipaTheme.agentIcon)
                                .frame(width: 7, height: 7)
                            Text(L10n.t("AI & โมเดล", "AI & Models"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WipaTheme.textPrimary)
                            Text(aiAllOK ? L10n.t("พร้อม \(aiReadyCount)/3", "\(aiReadyCount)/3 Ready") : L10n.t("ตั้งค่าเพิ่ม (\(aiReadyCount)/3)", "\(aiReadyCount)/3 Ready"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(WipaTheme.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(WipaTheme.textTertiary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(WipaTheme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.openSettings(tab: .permissionsHotkeys)
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(permsOK ? WipaTheme.statusReady : WipaTheme.agentIcon)
                                .frame(width: 7, height: 7)
                            Text(L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WipaTheme.textPrimary)
                            Text(permsOK ? L10n.t("ครบถ้วน", "All Ready") : L10n.t("ต้องเปิดเพิ่ม", "Action Needed"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(WipaTheme.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(WipaTheme.textTertiary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(WipaTheme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 8)

                    Button {
                        store.showOnboardingSheet = true
                    } label: {
                        Label(L10n.t("ตัวช่วยตั้งค่าเริ่มต้น", "Setup Wizard"), systemImage: "wand.and.stars")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("เปิดหน้าต่างแนะนำการตั้งค่าสิทธิ์และโหมดการทำงานเริ่มต้นอีกครั้ง", "Re-open the First-Run Setup Wizard"))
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
}
