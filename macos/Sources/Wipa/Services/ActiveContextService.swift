import Foundation
import AppKit
import ApplicationServices

struct DictationContextSnapshot: Equatable {
    let appName: String
    let bundleIdentifier: String
    let windowTitle: String
    let selectedText: String
    let surroundingText: String
    let inferredStyle: DictationStyle

    static let empty = DictationContextSnapshot(
        appName: "",
        bundleIdentifier: "",
        windowTitle: "",
        selectedText: "",
        surroundingText: "",
        inferredStyle: .natural
    )

    var hasSelectedText: Bool {
        !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var shortAppLabel: String {
        appName.isEmpty ? "แอปปัจจุบัน" : appName
    }

    func effectiveStyle(for preference: DictationStyle) -> DictationStyle {
        if preference == .autoContext {
            return inferredStyle
        }
        return preference
    }

    func promptContextBlock(includeScreenText: Bool) -> String {
        var lines: [String] = []
        if !appName.isEmpty {
            lines.append("Target macOS app: \(appName) (recommended tone: \(inferredStyle.rawValue))")
        }
        if includeScreenText {
            let cleanTitle = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty {
                lines.append("Active window title: \(String(cleanTitle.prefix(140)))")
            }
            let cleanSurrounding = surroundingText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanSurrounding.isEmpty {
                lines.append("Nearby text around cursor (use for spelling names, technical terms, and continuity — do NOT repeat it unless spoken):\n\"\"\"\n\(String(cleanSurrounding.prefix(450)))\n\"\"\"")
            }
        }
        guard !lines.isEmpty else { return "" }
        return "Active app context:\n" + lines.joined(separator: "\n")
    }
}

@MainActor
final class ActiveContextService: ObservableObject {
    static let shared = ActiveContextService()

    @Published var lastCapturedContext: DictationContextSnapshot = .empty

    private init() {}

    func captureSnapshot(readScreenText: Bool = true) -> DictationContextSnapshot {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let ownPID = ProcessInfo.processInfo.processIdentifier

        let appName: String
        let bundleID: String
        let targetPID: pid_t?

        if let frontApp, frontApp.processIdentifier != ownPID {
            appName = frontApp.localizedName ?? ""
            bundleID = frontApp.bundleIdentifier ?? ""
            targetPID = frontApp.processIdentifier
        } else {
            appName = frontApp?.localizedName ?? "Wipa"
            bundleID = frontApp?.bundleIdentifier ?? ""
            targetPID = frontApp?.processIdentifier
        }

        var windowTitle = ""
        var selectedText = ""
        var surroundingText = ""

        if AXIsProcessTrusted(), let pid = targetPID {
            let appElement = AXUIElementCreateApplication(pid)

            // Read focused window title
            if readScreenText,
               let focusedWindow = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute as CFString),
               let title = copyAXString(focusedWindow, attribute: kAXTitleAttribute as CFString) {
                windowTitle = title
            }

            // Read focused text element (selected text + nearby surrounding text)
            let systemWide = AXUIElementCreateSystemWide()
            let focusedElement = copyAXElement(systemWide, attribute: kAXFocusedUIElementAttribute as CFString)
                ?? copyAXElement(appElement, attribute: kAXFocusedUIElementAttribute as CFString)

            if let elem = focusedElement {
                if let sel = copyAXString(elem, attribute: kAXSelectedTextAttribute as CFString) {
                    selectedText = sel
                }

                if readScreenText,
                   let fullValue = copyAXString(elem, attribute: kAXValueAttribute as CFString),
                   !fullValue.isEmpty {
                    surroundingText = extractNearbyText(from: fullValue, element: elem)
                }
            }
        }

        let inferred = Self.classifyStyle(bundleID: bundleID, appName: appName, windowTitle: windowTitle)
        let snapshot = DictationContextSnapshot(
            appName: appName,
            bundleIdentifier: bundleID,
            windowTitle: windowTitle,
            selectedText: selectedText,
            surroundingText: surroundingText,
            inferredStyle: inferred
        )
        lastCapturedContext = snapshot
        WipaLogger.shared.info("Context", "Captured app='\(appName)' style=\(inferred.rawValue) selectedLen=\(selectedText.count) surroundingLen=\(surroundingText.count)")
        return snapshot
    }

    static func classifyStyle(bundleID: String, appName: String, windowTitle: String) -> DictationStyle {
        let bid = bundleID.lowercased()
        let name = appName.lowercased()
        let title = windowTitle.lowercased()

        // 0. Interactive AI Chat & AI Agent Apps -> Structured AI Prompt style
        let aiBundles = [
            "com.openai.chat", "com.anthropic.claudefordesktop", "com.google.antigravity",
            "ai.perplexity", "com.todesktop.230313mzl4w4u92" // Cursor
        ]
        let aiKeywords = [
            "chatgpt", "claude", "antigravity", "perplexity", "gemini",
            "ai studio", "aistudio", "notebooklm", "deepseek", "poe", "codex", "cursor"
        ]
        if aiBundles.contains(where: { bid.contains($0) })
            || aiKeywords.contains(where: { name.contains($0) || title.contains($0) }) {
            return .aiPrompt
        }

        // 1. Engineering / Code / Terminal
        let devBundles = [
            "com.apple.dt.xcode", "com.microsoft.vscode",
            "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable",
            "com.mitchellh.ghostty", "dev.zed.zed", "com.jetbrains"
        ]
        if devBundles.contains(where: { bid.contains($0) })
            || ["xcode", "visual studio code", "terminal", "iterm", "warp", "ghostty", "zed", "intellij", "pycharm", "webstorm"].contains(where: { name.contains($0) })
            || ["github", "pull request", "gitlab", "linear", "jira"].contains(where: { title.contains($0) }) {
            return .technical
        }

        // 2. Chat / Messaging
        let chatBundles = [
            "jp.naver.line.mac", "com.tinyspeck.slackmacgap", "com.hnc.discord",
            "net.whatsapp.whatsapp", "ru.keepcoder.telegram", "com.apple.mobilesms",
            "com.facebook.archon", "com.microsoft.teams", "com.tencent.xinwechat"
        ]
        if chatBundles.contains(where: { bid.contains($0) })
            || ["line", "slack", "discord", "whatsapp", "telegram", "messages", "messenger", "teams", "wechat"].contains(where: { name.contains($0) })
            || ["slack", "discord", "whatsapp", "messenger", "line"].contains(where: { title.contains($0) }) {
            return .casual
        }

        // 3. Email & Formal Documents
        let formalBundles = [
            "com.apple.mail", "com.microsoft.outlook", "com.readdle.smartemail",
            "com.apple.iwork.pages", "com.microsoft.word", "com.superhuman"
        ]
        if formalBundles.contains(where: { bid.contains($0) })
            || ["mail", "outlook", "spark", "superhuman", "pages", "microsoft word"].contains(where: { name.contains($0) })
            || ["gmail", "outlook", "google docs", "inbox", "compose"].contains(where: { title.contains($0) }) {
            return .formal
        }

        return .natural
    }

    // MARK: - Accessibility Helpers

    private func copyAXElement(_ parent: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(parent, attribute, &value)
        guard err == .success, let raw = value, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private func copyAXString(_ element: AXUIElement, attribute: CFString) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard err == .success, let str = value as? String else { return nil }
        return str
    }

    private func extractNearbyText(from fullValue: String, element: AXUIElement) -> String {
        var rangeRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef)
        if err == .success, let raw = rangeRef, CFGetTypeID(raw) == AXValueGetTypeID() {
            let axVal = raw as! AXValue
            var cfRange = CFRange(location: 0, length: 0)
            if AXValueGetValue(axVal, .cfRange, &cfRange) {
                let ns = fullValue as NSString
                let start = max(0, cfRange.location - 260)
                let end = min(ns.length, cfRange.location + cfRange.length + 140)
                if end > start {
                    return ns.substring(with: NSRange(location: start, length: end - start))
                }
            }
        }
        return String(fullValue.suffix(360))
    }
}
