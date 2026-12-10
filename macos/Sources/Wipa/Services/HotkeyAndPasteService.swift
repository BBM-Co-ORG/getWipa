import Foundation
import AppKit
import Carbon
import ApplicationServices

@MainActor
final class HotkeyAndPasteService: ObservableObject {
    static let shared = HotkeyAndPasteService()

    @Published var isAccessibilityTrusted: Bool = AXIsProcessTrusted()
    @Published var isHotkeyRegistered: Bool = false
    @Published var dictationHotkeyRegistered: Bool = false
    @Published var agentHotkeyRegistered: Bool = false
    @Published var slideHotkeyRegistered: Bool = false
    @Published var hotkeyWarningMessage: String?

    var onDictationHotkey: (() -> Void)?
    var onAgentHotkey: (() -> Void)?
    var onSlideCaptureHotkey: (() -> Void)?
    var onHoldToTalkStart: ((Bool) -> Void)? // true = hands-free double-tap lock, false = push-to-talk hold
    var onHoldToTalkRelease: (() -> Void)?
    var onHoldToTalkAbort: (() -> Void)?

    private var dictationHotKeyRef: EventHotKeyRef?
    private var agentHotKeyRef: EventHotKeyRef?
    private var slideHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private let dictationHotKeyID: UInt32 = 1
    private let agentHotKeyID: UInt32 = 2
    private let slideHotKeyID: UInt32 = 3
    private let signature: OSType = 0x57495041 // "WIPA"
    private var pollTimer: Timer?
    private var activeObserver: NSObjectProtocol?
    private var escapeGlobalMonitor: Any?
    private var escapeLocalMonitor: Any?
    private var holdFlagsGlobalMonitor: Any?
    private var holdFlagsLocalMonitor: Any?
    private var holdKeyGlobalMonitor: Any?
    private var holdKeyLocalMonitor: Any?
    private var holdPreset: HoldToTalkKeyPreset = .rightOption
    private var holdDoubleTapEnabled: Bool = true
    private var isTargetKeyDown: Bool = false
    private var isHoldingToTalk: Bool = false
    private var isHandsFreeLocked: Bool = false
    private var comboKeyPressedDuringHold: Bool = false
    private var lastQuickTapTime: Date?
    private var holdActivationTask: Task<Void, Never>?

    private init() {
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAccessibilityStatus()
                AudioRecorderService.shared.refreshMicrophoneStatus()
                SpeechService.shared.refreshStatus()
                SystemMeetingCaptureService.shared.refreshPermissionStatus()
                L10n.applyMainMenuTitles()
            }
        }
        startPermissionPolling()
    }

    private func startPermissionPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let trusted = AXIsProcessTrusted()
                if trusted != self.isAccessibilityTrusted {
                    self.isAccessibilityTrusted = trusted
                    WipaLogger.shared.info("Permissions", "Accessibility status changed -> \(trusted)")
                }
                if trusted {
                    self.pollTimer?.invalidate()
                    self.pollTimer = nil
                }
            }
        }
    }

    // MARK: - Accessibility

    func refreshAccessibilityStatus() {
        isAccessibilityTrusted = AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshAccessibilityStatus()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Global Carbon Hotkeys (Customizable Presets + Conflict Reporting)

    func registerHotkeys(
        dictationPreset: DictationHotkeyPreset? = nil,
        agentPreset: AgentHotkeyPreset? = nil,
        slidePreset: SlideHotkeyPreset? = nil
    ) {
        let dictationPreset = dictationPreset ?? WipaStore.shared.settings.dictationHotkey
        let agentPreset = agentPreset ?? WipaStore.shared.settings.agentHotkey
        let slidePreset = slidePreset ?? WipaStore.shared.settings.slideCaptureHotkey
        unregisterHotkeys()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, eventRef, _ in
            guard let eventRef else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr {
                let id = hotKeyID.id
                Task { @MainActor in
                    if id == 1 {
                        WipaLogger.shared.info("Hotkey", "Triggered Dictation hotkey")
                        HotkeyAndPasteService.shared.onDictationHotkey?()
                    } else if id == 2 {
                        WipaLogger.shared.info("Hotkey", "Triggered Agent hotkey")
                        HotkeyAndPasteService.shared.onAgentHotkey?()
                    } else if id == 3 {
                        WipaLogger.shared.info("Hotkey", "Triggered Slide Capture hotkey")
                        HotkeyAndPasteService.shared.onSlideCaptureHotkey?()
                    }
                }
            }
            return noErr
        }

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )

        let (dictKeyCode, dictMods) = keySpec(for: dictationPreset)
        let id1 = EventHotKeyID(signature: signature, id: dictationHotKeyID)
        let reg1 = RegisterEventHotKey(
            dictKeyCode,
            dictMods,
            id1,
            GetApplicationEventTarget(),
            0,
            &dictationHotKeyRef
        )

        let (agentKeyCode, agentMods) = keySpec(for: agentPreset)
        let id2 = EventHotKeyID(signature: signature, id: agentHotKeyID)
        let reg2 = RegisterEventHotKey(
            agentKeyCode,
            agentMods,
            id2,
            GetApplicationEventTarget(),
            0,
            &agentHotKeyRef
        )

        let (slideKeyCode, slideMods) = keySpec(for: slidePreset)
        let id3 = EventHotKeyID(signature: signature, id: slideHotKeyID)
        let reg3 = RegisterEventHotKey(
            slideKeyCode,
            slideMods,
            id3,
            GetApplicationEventTarget(),
            0,
            &slideHotKeyRef
        )

        dictationHotkeyRegistered = (installStatus == noErr && reg1 == noErr)
        agentHotkeyRegistered = (installStatus == noErr && reg2 == noErr)
        slideHotkeyRegistered = (installStatus == noErr && reg3 == noErr)
        isHotkeyRegistered = dictationHotkeyRegistered && agentHotkeyRegistered && slideHotkeyRegistered

        var warnings: [String] = []
        if !dictationHotkeyRegistered {
            warnings.append("คีย์ลัดพิมพ์เสียง \(dictationPreset.symbolLabel) ลงทะเบียนไม่สำเร็จ (OSStatus \(reg1)) — อาจชนกับแอปอื่น กรุณาเปลี่ยนปุ่มในหน้าตั้งค่า")
        }
        if !agentHotkeyRegistered {
            warnings.append("คีย์ลัดผู้ช่วย \(agentPreset.symbolLabel) ลงทะเบียนไม่สำเร็จ (OSStatus \(reg2)) — อาจชนกับแอปอื่น")
        }
        if !slideHotkeyRegistered {
            warnings.append("คีย์ลัดเก็บสไลด์ \(slidePreset.symbolLabel) ลงทะเบียนไม่สำเร็จ (OSStatus \(reg3)) — อาจชนกับแอปอื่น")
        }
        if dictationPreset == .optionSpace {
            warnings.append("หมายเหตุ: ⌥Space มักชนกับ ChatGPT Desktop หรือตัวสลับภาษา macOS แนะนำใช้ ⌥D หรือ ⌃⌥Space")
        }

        hotkeyWarningMessage = warnings.isEmpty ? nil : warnings.joined(separator: "\n")

        if isHotkeyRegistered {
            WipaLogger.shared.info("Hotkey", "Registered hotkeys: Dictation=\(dictationPreset.symbolLabel), Agent=\(agentPreset.symbolLabel), Slide=\(slidePreset.symbolLabel)")
        } else {
            WipaLogger.shared.error("Hotkey", "Hotkey conflict: install=\(installStatus), dict(\(dictationPreset.symbolLabel))=\(reg1), agent(\(agentPreset.symbolLabel))=\(reg2), slide(\(slidePreset.symbolLabel))=\(reg3)")
        }
    }

    func unregisterHotkeys() {
        if let ref = dictationHotKeyRef {
            UnregisterEventHotKey(ref)
            dictationHotKeyRef = nil
        }
        if let ref = agentHotKeyRef {
            UnregisterEventHotKey(ref)
            agentHotKeyRef = nil
        }
        if let ref = slideHotKeyRef {
            UnregisterEventHotKey(ref)
            slideHotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        dictationHotkeyRegistered = false
        agentHotkeyRegistered = false
        slideHotkeyRegistered = false
        isHotkeyRegistered = false
        stopHoldToTalkMonitor()
    }

    // MARK: - Hold-to-Talk (Push-to-Talk + Double-Tap Hands-Free Lock)

    func configureHoldToTalkMonitor(
        preset: HoldToTalkKeyPreset? = nil,
        doubleTapEnabled: Bool? = nil
    ) {
        stopHoldToTalkMonitor()
        holdPreset = preset ?? WipaStore.shared.settings.holdToTalkKey
        holdDoubleTapEnabled = doubleTapEnabled ?? WipaStore.shared.settings.enableDoubleTapHandsFree

        guard holdPreset != .disabled else {
            WipaLogger.shared.info("Hotkey", "Hold-to-Talk disabled")
            return
        }

        holdFlagsGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor in
                self?.handleModifierFlagsChanged(event)
            }
        }
        holdFlagsLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor in
                self?.handleModifierFlagsChanged(event)
            }
            return event
        }
        holdKeyGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleNonModifierKeyDuringHold(event)
            }
        }
        holdKeyLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleNonModifierKeyDuringHold(event)
            }
            return event
        }
        WipaLogger.shared.info("Hotkey", "Hold-to-Talk armed on \(holdPreset.symbolLabel) (doubleTapLock=\(holdDoubleTapEnabled))")
    }

    func resetHoldToTalkState() {
        holdActivationTask?.cancel()
        holdActivationTask = nil
        isHoldingToTalk = false
        isHandsFreeLocked = false
        isTargetKeyDown = false
        comboKeyPressedDuringHold = false
    }

    func stopHoldToTalkMonitor() {
        resetHoldToTalkState()
        if let m = holdFlagsGlobalMonitor { NSEvent.removeMonitor(m); holdFlagsGlobalMonitor = nil }
        if let m = holdFlagsLocalMonitor { NSEvent.removeMonitor(m); holdFlagsLocalMonitor = nil }
        if let m = holdKeyGlobalMonitor { NSEvent.removeMonitor(m); holdKeyGlobalMonitor = nil }
        if let m = holdKeyLocalMonitor { NSEvent.removeMonitor(m); holdKeyLocalMonitor = nil }
    }

    private func targetKeySpec(for preset: HoldToTalkKeyPreset) -> (keyCode: UInt16, flag: NSEvent.ModifierFlags)? {
        switch preset {
        case .rightOption: return (61, .option)
        case .fnGlobe: return (63, .function)
        case .rightCommand: return (54, .command)
        case .rightControl: return (62, .control)
        case .disabled: return nil
        }
    }

    private func handleNonModifierKeyDuringHold(_ event: NSEvent) {
        guard isTargetKeyDown else { return }
        comboKeyPressedDuringHold = true
        holdActivationTask?.cancel()
        holdActivationTask = nil
        if isHoldingToTalk {
            isHoldingToTalk = false
            WipaLogger.shared.info("Hotkey", "Combo key pressed while holding \(holdPreset.symbolLabel) — aborting push-to-talk")
            onHoldToTalkAbort?()
        }
    }

    private func handleModifierFlagsChanged(_ event: NSEvent) {
        guard let spec = targetKeySpec(for: holdPreset) else { return }
        guard event.keyCode == spec.keyCode else { return }

        let relevantFlags = event.modifierFlags.intersection([.option, .command, .control, .shift, .function])
        let isPressed = relevantFlags.contains(spec.flag)
        let otherModifiersPresent = !relevantFlags.subtracting([spec.flag]).isEmpty

        if isPressed && !isTargetKeyDown {
            // Target key just pressed down
            guard !otherModifiersPresent else { return }
            isTargetKeyDown = true
            comboKeyPressedDuringHold = false

            // If currently locked in Hands-Free mode, single tap stops & pastes
            if isHandsFreeLocked {
                isHandsFreeLocked = false
                lastQuickTapTime = nil
                WipaLogger.shared.info("Hotkey", "Hands-Free stop triggered via \(holdPreset.symbolLabel)")
                onHoldToTalkRelease?()
                return
            }

            // Check for Double-Tap Hands-Free Lock
            if holdDoubleTapEnabled, let prev = lastQuickTapTime, Date().timeIntervalSince(prev) <= 0.36 {
                lastQuickTapTime = nil
                isHandsFreeLocked = true
                WipaLogger.shared.info("Hotkey", "Double-Tap Hands-Free lock triggered via \(holdPreset.symbolLabel)")
                onHoldToTalkStart?(true)
                return
            }

            // Arm Push-to-Talk hold after 160ms debounce (avoids false trigger on normal shortcuts)
            holdActivationTask?.cancel()
            holdActivationTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 160_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.isTargetKeyDown, !self.comboKeyPressedDuringHold, !self.isHandsFreeLocked else { return }
                self.isHoldingToTalk = true
                self.lastQuickTapTime = nil
                WipaLogger.shared.info("Hotkey", "Hold-to-Talk started (\(self.holdPreset.symbolLabel))")
                self.onHoldToTalkStart?(false)
            }
        } else if !isPressed && isTargetKeyDown {
            // Target key just released
            isTargetKeyDown = false
            holdActivationTask?.cancel()
            holdActivationTask = nil

            if isHoldingToTalk {
                isHoldingToTalk = false
                WipaLogger.shared.info("Hotkey", "Hold-to-Talk released (\(holdPreset.symbolLabel))")
                onHoldToTalkRelease?()
            } else if !comboKeyPressedDuringHold && !isHandsFreeLocked {
                lastQuickTapTime = Date()
            }
            comboKeyPressedDuringHold = false
        }
    }

    private func keySpec(for preset: DictationHotkeyPreset) -> (UInt32, UInt32) {
        switch preset {
        case .optionD:
            return (UInt32(kVK_ANSI_D), UInt32(optionKey))
        case .controlOptionSpace:
            return (UInt32(kVK_Space), UInt32(controlKey | optionKey))
        case .commandShiftD:
            return (UInt32(kVK_ANSI_D), UInt32(cmdKey | shiftKey))
        case .optionW:
            return (UInt32(kVK_ANSI_W), UInt32(optionKey))
        case .optionSpace:
            return (UInt32(kVK_Space), UInt32(optionKey))
        }
    }

    private func keySpec(for preset: AgentHotkeyPreset) -> (UInt32, UInt32) {
        switch preset {
        case .optionA:
            return (UInt32(kVK_ANSI_A), UInt32(optionKey))
        case .controlOptionA:
            return (UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey))
        case .commandShiftA:
            return (UInt32(kVK_ANSI_A), UInt32(cmdKey | shiftKey))
        case .optionShiftSpace:
            return (UInt32(kVK_Space), UInt32(optionKey | shiftKey))
        }
    }

    private func keySpec(for preset: SlideHotkeyPreset) -> (UInt32, UInt32) {
        switch preset {
        case .optionS:
            return (UInt32(kVK_ANSI_S), UInt32(optionKey))
        case .controlOptionS:
            return (UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey))
        case .commandShiftS:
            return (UInt32(kVK_ANSI_S), UInt32(cmdKey | shiftKey))
        case .optionShiftS:
            return (UInt32(kVK_ANSI_S), UInt32(optionKey | shiftKey))
        }
    }

    // MARK: - Escape Key Cancel Monitor (Active During Voice Dictation / Agent Capture)

    func startEscapeCancelMonitor(onEscape: @escaping @MainActor () -> Void) {
        stopEscapeCancelMonitor()
        escapeGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in
                    WipaLogger.shared.info("Hotkey", "Escape pressed globally — cancelling active recording")
                    onEscape()
                }
            }
        }
        escapeLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                Task { @MainActor in
                    WipaLogger.shared.info("Hotkey", "Escape pressed locally — cancelling active recording")
                    onEscape()
                }
                return nil
            }
            return event
        }
    }

    func stopEscapeCancelMonitor() {
        if let m = escapeGlobalMonitor {
            NSEvent.removeMonitor(m)
            escapeGlobalMonitor = nil
        }
        if let m = escapeLocalMonitor {
            NSEvent.removeMonitor(m)
            escapeLocalMonitor = nil
        }
    }

    // MARK: - Copy & Auto-Paste into Active App (with Optional Clipboard Restoration)

    private struct SavedPasteboardItem {
        let entries: [(NSPasteboard.PasteboardType, Data)]
    }

    private func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [SavedPasteboardItem] {
        guard let items = pasteboard.pasteboardItems, !items.isEmpty else { return [] }
        return items.compactMap { item in
            let entries: [(NSPasteboard.PasteboardType, Data)] = item.types.compactMap { type in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
            return entries.isEmpty ? nil : SavedPasteboardItem(entries: entries)
        }
    }

    private func restorePasteboard(_ saved: [SavedPasteboardItem], to pasteboard: NSPasteboard) {
        guard !saved.isEmpty else { return }
        pasteboard.clearContents()
        let objects: [NSPasteboardItem] = saved.map { savedItem in
            let pbItem = NSPasteboardItem()
            for (type, data) in savedItem.entries {
                pbItem.setData(data, forType: type)
            }
            return pbItem
        }
        pasteboard.writeObjects(objects)
    }

    func copyAndAutoPaste(
        text: String,
        autoPaste: Bool,
        preserveClipboard: Bool = true,
        pressEnterAfterPaste: Bool = false
    ) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            WipaLogger.shared.warning("Paste", "Skipped paste because text is empty")
            return false
        }

        let pasteboard = NSPasteboard.general
        refreshAccessibilityStatus()
        let willAutoPaste = autoPaste && isAccessibilityTrusted

        let savedClipboard: [SavedPasteboardItem] = (willAutoPaste && preserveClipboard)
            ? snapshotPasteboard(pasteboard)
            : []

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let pasteChangeCount = pasteboard.changeCount

        guard willAutoPaste else {
            WipaLogger.shared.info("Paste", "Copied \(text.count) chars to clipboard (autoPaste=\(autoPaste), trusted=\(isAccessibilityTrusted))")
            return false
        }

        WipaLogger.shared.info("Paste", "Auto-pasting \(text.count) chars via CGEvent Cmd+V (preserveClipboard=\(preserveClipboard), autoEnter=\(pressEnterAfterPaste))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            Self.simulateCommandV()
            if pressEnterAfterPaste {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    Self.simulateReturnKey()
                    WipaLogger.shared.info("Paste", "Simulated Return key for voice auto-submit")
                }
            }
            if preserveClipboard && !savedClipboard.isEmpty {
                let restoreDelay = pressEnterAfterPaste ? 0.40 : 0.32
                DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) {
                    if pasteboard.changeCount == pasteChangeCount {
                        self.restorePasteboard(savedClipboard, to: pasteboard)
                        WipaLogger.shared.info("Paste", "Restored previous clipboard contents after auto-paste")
                    }
                }
            }
        }
        return true
    }

    private static func simulateCommandV() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private static func simulateReturnKey() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Return), keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Return), keyDown: false)
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
