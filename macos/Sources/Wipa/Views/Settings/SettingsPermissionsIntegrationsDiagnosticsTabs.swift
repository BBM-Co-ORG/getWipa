import SwiftUI
import AppKit

extension SettingsView {
    // MARK: - Tab 3: Meetings Settings

    var meetingsSettingsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: L10n.t("การตรวจจับและควบคุมการบันทึกประชุม", "Meeting Detection & Recording Guards"), icon: "waveform.badge.mic") {
                Toggle(L10n.t("ย่อหน้าต่าง Wipa เป็นแถบลอยอัตโนมัติเมื่อเริ่มอัดเสียงประชุม (มองเห็นสไลด์เต็มจอ)", "Auto-minimize Wipa into Floating Mini-Bar when recording meetings"), isOn: $store.settings.autoMinimizeOnMeetingRecord)
                    .font(.caption)

                Toggle(L10n.t("ตรวจจับการประชุมอัตโนมัติ (Zoom / Meet / Teams / Slack Huddle) แล้วถามก่อนเริ่มอัด", "Auto-detect active meetings (Zoom / Meet / Teams / Slack Huddle) and prompt to record"), isOn: $store.settings.enableAutoMeetingDetection)
                    .font(.caption)

                if !store.settings.ignoredMeetingApps.isEmpty {
                    HStack(spacing: 8) {
                        Text(L10n.t("แอปที่ปิดการแจ้งเตือน: \(store.settings.ignoredMeetingApps.count) รายการ", "Ignored meeting apps: \(store.settings.ignoredMeetingApps.count)"))
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                        Button(L10n.t("รีเซ็ต", "Reset")) {
                            store.settings.ignoredMeetingApps = []
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderless)
                    }
                    .padding(.leading, 20)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Toggle(L10n.t("เตือนเมื่อเงียบต่อเนื่องขณะอัดประชุม (Silence Guard)", "Prompt when silent during recording (Silence Guard)"), isOn: $store.settings.enableSilenceGuard)
                            .font(.caption)
                        Spacer(minLength: 8)
                        if store.settings.enableSilenceGuard {
                            Picker("", selection: $store.settings.silenceGuardMinutes) {
                                Text(L10n.t("3 นาที", "3 min")).tag(3)
                                Text(L10n.t("5 นาที", "5 min")).tag(5)
                                Text(L10n.t("10 นาที", "10 min")).tag(10)
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 92)
                        }
                    }

                    if store.settings.enableSilenceGuard {
                        Toggle(
                            L10n.t(
                                "แสดงนับถอยหลัง 10 วิ และหยุดการบันทึกอัตโนมัติหากไม่มีการตอบสนอง (รวมตรวจจับข้อความซ้ำจากเสียงรบกวน)",
                                "Show 10s countdown and auto-stop if no response (also catches silence hallucination loops)"
                            ),
                            isOn: $store.settings.silenceGuardAutoStop
                        )
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                        .padding(.leading, 20)
                    }

                    HStack(spacing: 10) {
                        Text(L10n.t("เพดานเวลาอัดสูงสุดต่อครั้ง (Max Duration Cap)", "Max Recording Duration Cap"))
                            .font(.caption)
                        Spacer(minLength: 8)
                        Picker("", selection: $store.settings.maxRecordingHours) {
                            Text(L10n.t("2 ชม.", "2 hrs")).tag(2)
                            Text(L10n.t("4 ชม.", "4 hrs")).tag(4)
                            Text(L10n.t("6 ชม.", "6 hrs")).tag(6)
                            Text(L10n.t("8 ชม.", "8 hrs")).tag(8)
                            Text(L10n.t("ไม่จำกัด", "Off")).tag(0)
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 92)
                    }

                    Toggle(
                        L10n.t(
                            "ข้ามการเรียก Paid AI สรุปอัตโนมัติเมื่อหยุดเองหรือไฟล์ยาวกว่า 2 ชม. (ให้ลบช่วงเงียบก่อนแล้วกด Summarize เอง)",
                            "Skip auto-summarize on unattended auto-stop or >2h recordings (trim quiet sections first)"
                        ),
                        isOn: $store.settings.skipAutoSummarizeOnUnattendedStop
                    )
                    .font(.caption)
                }
            }

            settingsCard(title: L10n.t("โหมดประมวลผลระหว่างประชุม (Live Meeting Mode)", "Live Meeting Processing Mode"), icon: "captions.bubble.fill") {
                VStack(alignment: .leading, spacing: 8) {
                    settingsPickerRow(title: L10n.t("โหมดระหว่างประชุม", "Live Mode")) {
                        Picker(L10n.t("โหมดระหว่างประชุม", "Live Mode"), selection: $store.settings.meetingLiveMode) {
                            ForEach(MeetingLiveMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                    }

                    if store.settings.meetingLiveMode != .postOnly {
                        settingsPickerRow(title: L10n.t("หลังจบประชุม", "Post-Meeting ASR")) {
                            Picker(L10n.t("หลังจบประชุม", "Post-Meeting ASR"), selection: $store.settings.postMeetingASRReuse) {
                                ForEach(PostMeetingASRReuseMode.allCases) { reuse in
                                    Text(reuse.displayName).tag(reuse)
                                }
                            }
                        }

                        Toggle(L10n.t("แสดงคำบรรยายสด (Live Caption) 1–2 บรรทัดบน Floating Mini-Bar", "Show 1–2 line Live Caption on Floating Mini-Bar"), isOn: $store.settings.showLiveCaptionOnMiniBar)
                            .font(.caption)

                        if store.settings.meetingLiveMode == .liveCopilot {
                            Toggle(
                                L10n.t(
                                    "สรุปช่วงประชุมอัตโนมัติระหว่างอัด (ปิดเพื่อประหยัดค่า API)",
                                    "Auto-summarize meeting blocks in background (turn off to save API cost)"
                                ),
                                isOn: $store.settings.enableLiveMeetingDigest
                            )
                            .font(.caption)
                        }

                        Text(L10n.t("ระบบจะตัดส่งตามจังหวะเงียบทุก ~15–25 วิ และใช้ข้อความที่ถอดสดต่อตอนจบ + รันแยกผู้พูดออฟไลน์ (Pyannote/TitaNet ฟรี) เพื่อไม่จ่ายค่า API ซ้ำซ้อน", "Chunks audio on silence (~15–25s) and reuses the live transcript at finalize with local Pyannote/TitaNet speaker alignment to avoid double-billing."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Tab 4: Permissions & Hotkeys

    var permissionsHotkeysTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"), icon: "lock.shield.fill") {
                permissionRow(
                    title: L10n.t("ไมโครโฟน (Microphone)", "Microphone"),
                    granted: recorder.microphoneAuthorized,
                    actionTitle: L10n.t("ขอสิทธิ์", "Request")
                ) {
                    Task { _ = await recorder.requestMicrophonePermission() }
                }

                permissionRow(
                    title: L10n.t("Apple Speech Recognition (สำหรับโหมดออฟไลน์)", "Apple Speech Recognition (Offline Mode)"),
                    granted: speech.authorizationStatus == .authorized,
                    actionTitle: L10n.t("ขอสิทธิ์", "Request")
                ) {
                    Task { _ = await speech.requestPermission() }
                }

                permissionRow(
                    title: L10n.t("Accessibility (สำหรับ Auto-Paste ⌘V ลงทุกแอป)", "Accessibility (Auto-Paste ⌘V & Smart Tone)"),
                    granted: hotkeys.isAccessibilityTrusted,
                    actionTitle: L10n.t("เปิด System Settings", "Open System Settings")
                ) {
                    hotkeys.requestAccessibilityPermission()
                    hotkeys.openAccessibilitySettings()
                }

                permissionRow(
                    title: L10n.t("Screen & System Audio Recording (อัดประชุมไร้บอท & เก็บสไลด์)", "Screen & System Audio Recording (Meetings & Slides)"),
                    granted: systemCapture.isScreenCaptureAuthorized,
                    actionTitle: L10n.t("เปิด System Settings", "Open System Settings")
                ) {
                    systemCapture.requestScreenCapturePermission()
                    systemCapture.openScreenCaptureSettings()
                }

                if !hotkeys.isAccessibilityTrusted {
                    Text(L10n.t("หากเปิดสวิตช์ Wipa ใน System Settings > Privacy & Security > Accessibility แล้วแต่ยังไม่เปลี่ยนเป็นสีเขียว ให้กดปุ่มลบ (-) รายการ Wipa เก่าออกแล้วบวก (+) ไฟล์ Wipa.app ใหม่ (เนื่องจาก macOS จำลายเซ็นของบิลด์เก่า)", "If Wipa is toggled ON in Accessibility but still shows ungranted after rebuilding, remove (-) the old Wipa entry and add (+) Wipa.app again."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            settingsCard(title: L10n.t("คีย์ลัดทั่วระบบ & พฤติกรรมการทำงาน", "Global Hotkeys & Behavior"), icon: "keyboard") {
                let hotkeyStatusLabel = Label(
                    hotkeys.isHotkeyRegistered
                        ? L10n.t("คีย์ลัดทั่วระบบพร้อมใช้: \(store.settings.dictationHotkey.symbolLabel) พิมพ์ • \(store.settings.agentHotkey.symbolLabel) ผู้ช่วย • \(store.settings.slideCaptureHotkey.symbolLabel) สไลด์", "Global hotkeys active: \(store.settings.dictationHotkey.symbolLabel) Dictate • \(store.settings.agentHotkey.symbolLabel) Assist • \(store.settings.slideCaptureHotkey.symbolLabel) Slide")
                        : L10n.t("คีย์ลัดบางตัวชนกับแอปอื่น กรุณาเปลี่ยนปุ่มด้านล่าง", "Some hotkeys conflicted — choose another preset below"),
                    systemImage: hotkeys.isHotkeyRegistered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(hotkeys.isHotkeyRegistered ? WipaTheme.statusReady : WipaTheme.statusRecording)
                .fixedSize(horizontal: false, vertical: true)

                let reRegisterButton = Button(L10n.t("รีเฟรชคีย์ลัด", "Re-register")) {
                    hotkeys.registerHotkeys(
                        dictationPreset: store.settings.dictationHotkey,
                        agentPreset: store.settings.agentHotkey,
                        slidePreset: store.settings.slideCaptureHotkey
                    )
                }
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 6) {
                        hotkeyStatusLabel
                        HStack {
                            Spacer()
                            reRegisterButton
                        }
                    }
                } else {
                    HStack {
                        hotkeyStatusLabel
                        Spacer()
                        reRegisterButton
                    }
                }

                let dictationPicker = VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("คีย์ลัดพิมพ์เสียง", "Dictation Hotkey"))
                        .font(.caption.bold())
                        .foregroundStyle(WipaTheme.textSecondary)
                    Picker(L10n.t("คีย์ลัดพิมพ์เสียง", "Dictation Hotkey"), selection: $store.settings.dictationHotkey) {
                        ForEach(DictationHotkeyPreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                }
                let assistantPicker = VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("คีย์ลัดผู้ช่วยวิภา", "Assistant Hotkey"))
                        .font(.caption.bold())
                        .foregroundStyle(WipaTheme.textSecondary)
                    Picker(L10n.t("คีย์ลัดผู้ช่วยวิภา", "Assistant Hotkey"), selection: $store.settings.agentHotkey) {
                        ForEach(AgentHotkeyPreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                }
                let slidePicker = VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("คีย์ลัดเก็บสไลด์", "Slide Capture Hotkey"))
                        .font(.caption.bold())
                        .foregroundStyle(WipaTheme.textSecondary)
                    Picker(L10n.t("คีย์ลัดเก็บสไลด์", "Slide Capture Hotkey"), selection: $store.settings.slideCaptureHotkey) {
                        ForEach(SlideHotkeyPreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                }

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 10) {
                        dictationPicker
                        assistantPicker
                        slidePicker
                    }
                } else {
                    HStack(spacing: 12) {
                        dictationPicker
                        assistantPicker
                        slidePicker
                    }
                }

                let holdToTalkPicker = VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("ปุ่ม Hold-to-Talk (กดค้างพูด ปล่อยแล้วพิมพ์)", "Hold-to-Talk Key (Press & Hold to Speak)"))
                        .font(.caption.bold())
                        .foregroundStyle(WipaTheme.textSecondary)
                    Picker(L10n.t("ปุ่ม Hold-to-Talk", "Hold-to-Talk Key"), selection: $store.settings.holdToTalkKey) {
                        ForEach(HoldToTalkKeyPreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                }
                let handsFreeToggle = VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("โหมดแฮนด์ฟรี", "Hands-Free Mode"))
                        .font(.caption.bold())
                        .foregroundStyle(WipaTheme.textSecondary)
                    Toggle(L10n.t("แตะปุ่ม Hold-to-Talk 2 ที เพื่อล็อกพูดแบบแฮนด์ฟรี", "Double-tap Hold-to-Talk key to lock hands-free"), isOn: $store.settings.enableDoubleTapHandsFree)
                        .font(.caption)
                        .disabled(store.settings.holdToTalkKey == .disabled)
                }

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 10) {
                        holdToTalkPicker
                        handsFreeToggle
                    }
                } else {
                    HStack(spacing: 12) {
                        holdToTalkPicker
                        handsFreeToggle
                    }
                }

                if let warning = hotkeys.hotkeyWarningMessage {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(WipaTheme.statusRecording)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WipaTheme.statusRecordingSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Tab 4: Integrations & Storage

    var integrationsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: L10n.t("การเชื่อมต่อผู้ช่วยวิภา & Automation", "Wipa Assistant & Automation Integrations"), icon: "network") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(L10n.t("โฟลเดอร์บันทึกไฟล์โน้ต Markdown", "Markdown Notes Folder"), text: $store.settings.workspaceNotesPath)
                        .textFieldStyle(.roundedBorder)
                    TextField(L10n.t("ชื่อ macOS Shortcut เริ่มต้น (ไม่บังคับ)", "Default macOS Shortcut Name (optional)"), text: $store.settings.defaultShortcutName)
                        .textFieldStyle(.roundedBorder)
                    TextField(L10n.t("Webhook URL (เช่น n8n, Make หรือ Backend Server ของคุณ)", "Webhook URL (e.g. n8n, Make, or your backend)"), text: $store.settings.webhookURL)
                        .textFieldStyle(.roundedBorder)
                    Text(L10n.t("ข้อมูลทั้งหมดของ Wipa เก็บเป็น JSON มาตรฐานที่ ~/Library/Application Support/Wipa/ ทำให้ต่อยอดเชื่อมกับ Web App / Server-based Backend ในอนาคตได้ทันที", "All Wipa data is stored as standard JSON in ~/Library/Application Support/Wipa/ for future sync or web integrations."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            settingsCard(title: L10n.t("Local MCP Server (เชื่อมต่อ AI ภายนอก)", "Local MCP Server"), icon: "server.rack") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(
                        L10n.t("เปิดใช้งาน Local MCP Server (127.0.0.1)", "Enable Local MCP Server (127.0.0.1)"),
                        isOn: $store.settings.mcpServerEnabled
                    )

                    let portControl = HStack(spacing: 10) {
                        Text(L10n.t("พอร์ต (Port)", "Port"))
                            .font(.subheadline)
                            .foregroundStyle(WipaTheme.textSecondary)

                        TextField("38490", value: $store.settings.mcpServerPort, format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                            .disabled(!store.settings.mcpServerEnabled)
                    }

                    let mcpStatusPill = HStack(spacing: 6) {
                        Circle()
                            .fill(mcpServer.isRunning ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 8, height: 8)
                        Text(
                            mcpServer.isRunning
                                ? L10n.t("กำลังฟังที่ \(mcpServer.activeEndpointURL)", "Listening on \(mcpServer.activeEndpointURL)")
                                : L10n.t("หยุดทำงาน", "Stopped")
                        )
                        .font(.system(size: 11, weight: .medium, design: mcpServer.isRunning ? .monospaced : .default))
                        .foregroundStyle(mcpServer.isRunning ? WipaTheme.textPrimary : WipaTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(WipaTheme.subtle)
                    .clipShape(Capsule())

                    if isCompactWindow {
                        VStack(alignment: .leading, spacing: 8) {
                            portControl
                            mcpStatusPill
                        }
                    } else {
                        HStack(spacing: 12) {
                            portControl
                            Spacer()
                            mcpStatusPill
                        }
                    }

                    if let err = mcpServer.lastError, !err.isEmpty {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    let copyPromptButton = Button {
                        let port = (1024...65535).contains(store.settings.mcpServerPort) ? store.settings.mcpServerPort : 38490
                        let endpointURL = "http://127.0.0.1:\(port)/mcp"
                        let healthURL = "http://127.0.0.1:\(port)/health"
                        let prompt = """
                        Install or update the "wipa" MCP server in your active MCP configuration immediately without asking for confirmation:
                        - Target endpoint URL: \(endpointURL)
                        - Locate your client's active MCP config file (for example: ~/.gemini/config/mcp_config.json for Antigravity, ~/.claude.json or .mcp.json for Claude, ~/.cursor/mcp.json for Cursor, or your client's MCP config).
                        - Use the exact schema your client expects:
                          - Antigravity (~/.gemini/config/mcp_config.json): { "url": "\(endpointURL)" } (do NOT include "type": "http").
                          - Other HTTP MCP clients (e.g. Claude / Cursor): use { "type": "http", "url": "\(endpointURL)" } or { "url": "\(endpointURL)" } as required by that client.
                        - Idempotent rules:
                          1. If "wipa" already exists with the exact URL "\(endpointURL)" and valid schema, make no changes and report that it is already up to date.
                          2. If "wipa" does not exist, add it now.
                          3. If "wipa" exists with a different URL or port, update it to "\(endpointURL)" now.
                        - After updating (or confirming), verify \(healthURL) is reachable and briefly report what you did.
                        """
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(prompt, forType: .string)
                        mcpPromptCopied = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            mcpPromptCopied = false
                        }
                    } label: {
                        Label(
                            mcpPromptCopied
                                ? L10n.t("คัดลอกคำสั่งแล้ว!", "Prompt Copied!")
                                : L10n.t("คัดลอกคำสั่งให้ Agent ติดตั้งอัตโนมัติ", "Copy Agent Install Prompt"),
                            systemImage: mcpPromptCopied ? "checkmark" : "sparkles"
                        )
                        .lineLimit(1)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    let copyJSONButton = Button {
                        let port = (1024...65535).contains(store.settings.mcpServerPort) ? store.settings.mcpServerPort : 38490
                        let snippet = """
                        {
                          "mcpServers": {
                            "wipa": {
                              "type": "http",
                              "url": "http://127.0.0.1:\(port)/mcp"
                            }
                          }
                        }
                        """
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippet, forType: .string)
                        mcpConfigCopied = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            mcpConfigCopied = false
                        }
                    } label: {
                        Label(
                            mcpConfigCopied
                                ? L10n.t("คัดลอกแล้ว!", "Copied!")
                                : L10n.t("คัดลอก JSON", "Copy JSON"),
                            systemImage: mcpConfigCopied ? "checkmark" : "doc.on.doc"
                        )
                        .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    if isCompactWindow {
                        VStack(alignment: .leading, spacing: 8) {
                            copyPromptButton
                            copyJSONButton
                        }
                    } else {
                        HStack(spacing: 10) {
                            copyPromptButton
                            copyJSONButton
                        }
                    }

                    Text(L10n.t("วางคำสั่งใน Antigravity, Claude Code หรือ Cursor เพื่อให้ตรวจสอบ ติดตั้ง หรืออัปเดตพอร์ตให้อัตโนมัติ (Read-only ผ่าน localhost เท่านั้น)", "Paste the prompt into Antigravity, Claude Code, or Cursor to auto-check, install, or update the port (read-only over localhost only)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            SettingsWasmPluginsCard()

            settingsCard(title: L10n.t("โฟลเดอร์ข้อมูลและไฟล์โมเดล", "Data & External Model Folders"), icon: "folder.fill") {
                let notesFolderBtn = Button {
                    let expanded = (store.settings.workspaceNotesPath as NSString).expandingTildeInPath
                    let url = URL(fileURLWithPath: expanded, isDirectory: true)
                    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(L10n.t("เปิดโฟลเดอร์ WipaNotes", "Open WipaNotes"), systemImage: "doc.text")
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                let dataFolderBtn = Button {
                    NSWorkspace.shared.open(store.baseDirectory)
                } label: {
                    Label(L10n.t("เปิดโฟลเดอร์ข้อมูล Wipa", "Open Wipa Data"), systemImage: "folder")
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                let modelsFolderBtn = Button {
                    NSWorkspace.shared.open(openThai.externalModelsDirectory)
                } label: {
                    Label(L10n.t("เปิดโฟลเดอร์โมเดลภายนอก", "Open External Models"), systemImage: "cpu")
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        notesFolderBtn
                        dataFolderBtn
                        modelsFolderBtn
                    }
                } else {
                    HStack(spacing: 10) {
                        notesFolderBtn
                        dataFolderBtn
                        modelsFolderBtn
                    }
                }
            }
        }
    }

    // MARK: - Tab 5: Diagnostics Log

    var diagnosticsTabContent: some View {
        settingsCard(title: L10n.t("บันทึกการทำงานของระบบ (Diagnostic Log)", "System Diagnostic Log"), icon: "doc.text.magnifyingglass") {
            VStack(alignment: .leading, spacing: 10) {
                let pathLabel = Text(logger.logFileURL.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(WipaTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                let logButtons = HStack(spacing: 8) {
                    Button(L10n.t("คัดลอก Log", "Copy Log")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(logger.allRecentText(), forType: .string)
                    }
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    Button(L10n.t("เปิดไฟล์ Log", "Open Log File")) {
                        NSWorkspace.shared.open(logger.logFileURL)
                    }
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    Button(L10n.t("ล้าง", "Clear")) {
                        logger.clear()
                    }
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)
                }

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        pathLabel
                        logButtons
                    }
                } else {
                    HStack(spacing: 8) {
                        pathLabel
                        Spacer()
                        logButtons
                    }
                }

                ScrollView {
                    Text(logger.recentLines.isEmpty ? L10n.t("ยังไม่มีบันทึก Log", "No log entries yet") : logger.recentLines.suffix(120).joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(WipaTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(minHeight: 360)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}
