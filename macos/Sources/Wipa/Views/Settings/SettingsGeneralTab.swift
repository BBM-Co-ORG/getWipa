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

                let aiStatusButton = readinessStatusButton(
                    title: L10n.t("AI & โมเดล", "AI & Models"),
                    statusText: aiAllOK
                        ? L10n.t("พร้อม \(aiReadyCount)/3", "\(aiReadyCount)/3 Ready")
                        : L10n.t("ตั้งค่าเพิ่ม (\(aiReadyCount)/3)", "\(aiReadyCount)/3 Ready"),
                    isOK: aiAllOK
                ) {
                    store.openSettings(tab: .aiModels)
                }

                let permsStatusButton = readinessStatusButton(
                    title: L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"),
                    statusText: permsOK ? L10n.t("ครบถ้วน", "All Ready") : L10n.t("ต้องเปิดเพิ่ม", "Action Needed"),
                    isOK: permsOK
                ) {
                    store.openSettings(tab: .permissionsHotkeys)
                }

                let wizardButton = Button {
                    store.showOnboardingSheet = true
                } label: {
                    Label(L10n.t("ตัวช่วยตั้งค่าเริ่มต้น", "Setup Wizard"), systemImage: "wand.and.stars")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help(L10n.t("เปิดหน้าต่างแนะนำการตั้งค่าสิทธิ์และโหมดการทำงานเริ่มต้นอีกครั้ง", "Re-open the First-Run Setup Wizard"))

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        aiStatusButton
                        permsStatusButton
                        HStack {
                            Spacer()
                            wizardButton
                        }
                        .padding(.top, 2)
                    }
                } else {
                    HStack(spacing: 12) {
                        aiStatusButton
                        permsStatusButton
                        Spacer(minLength: 8)
                        wizardButton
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
                            let noticeContent = HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                    .foregroundStyle(WipaTheme.dictationInk)
                                Text(L10n.t(
                                    "รีสตาร์ท Wipa เพื่อให้เมนูระบบ macOS (แก้ไข/หน้าต่าง/เกี่ยวกับ) เปลี่ยนเป็นภาษาไทยครบ 100%",
                                    "Restart Wipa so all macOS system menus (Edit / Window / About) match English 100%."
                                ))
                                .font(.caption)
                                .foregroundStyle(WipaTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            let restartButton = Button(L10n.t("รีสตาร์ทตอนนี้", "Restart Now")) {
                                L10n.relaunchApp()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(WipaTheme.prismCobalt)
                            .controlSize(.mini)
                            .fixedSize(horizontal: true, vertical: false)

                            Group {
                                if isCompactWindow {
                                    VStack(alignment: .leading, spacing: 6) {
                                        noticeContent
                                        HStack {
                                            Spacer()
                                            restartButton
                                        }
                                    }
                                } else {
                                    HStack(spacing: 8) {
                                        noticeContent
                                        Spacer()
                                        restartButton
                                    }
                                }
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

    private func readinessStatusButton(
        title: String,
        statusText: String,
        isOK: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Circle()
                    .fill(isOK ? WipaTheme.statusReady : WipaTheme.agentIcon)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .lineLimit(1)
                if isCompactWindow {
                    Spacer(minLength: 6)
                }
                Text(statusText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textTertiary)
            }
            .frame(maxWidth: isCompactWindow ? .infinity : nil, alignment: .leading)
            .fixedSize(horizontal: !isCompactWindow, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, isCompactWindow ? 9 : 7)
            .background(WipaTheme.subtle)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
