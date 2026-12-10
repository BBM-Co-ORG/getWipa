import Foundation
import AppKit
import os

enum L10n {
    private static let lock = OSAllocatedUnfairLock<AppLanguage>(initialState: .system)

    static var currentLanguage: AppLanguage {
        lock.withLock { $0 }
    }

    private static let launchEnglish: Bool = {
        let preferred = Bundle.main.preferredLocalizations.first?.lowercased()
            ?? Locale.preferredLanguages.first?.lowercased()
            ?? "en"
        return !preferred.hasPrefix("th")
    }()

    static var needsRestartForSystemMenus: Bool {
        isEnglish != launchEnglish
    }

    static var isEnglish: Bool {
        switch currentLanguage {
        case .english:
            return true
        case .thai:
            return false
        case .system:
            // Respect actual macOS system preferred languages (not overridden app bundle fallback)
            let globalLangs = (UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String])
                ?? Locale.preferredLanguages
            let preferred = globalLangs.first?.lowercased() ?? "en"
            return !preferred.hasPrefix("th")
        }
    }

    static func t(_ thai: String, _ english: String) -> String {
        isEnglish ? english : thai
    }

    @MainActor
    static func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            Task { @MainActor in
                NSApp.terminate(nil)
            }
        }
    }

    @MainActor
    static func applyLanguage(_ language: AppLanguage) {
        lock.withLock { $0 = language }

        // Persist macOS bundle language preference for native system panels/submenus
        switch language {
        case .system:
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .thai:
            UserDefaults.standard.set(["th", "en"], forKey: "AppleLanguages")
        case .english:
            UserDefaults.standard.set(["en", "th"], forKey: "AppleLanguages")
        }

        // Update top-level macOS Menu Bar titles live without requiring restart
        applyMainMenuTitles()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            applyMainMenuTitles()
        }
    }

    @MainActor
    static func applyMainMenuTitles() {
        guard let mainMenu = NSApp?.mainMenu else { return }
        let english = isEnglish

        let mapping: [(matches: Set<String>, th: String, en: String)] = [
            (["File", "ไฟล์"], "ไฟล์", "File"),
            (["Edit", "แก้ไข"], "แก้ไข", "Edit"),
            (["Voice & Meetings", "เสียง & ประชุม"], "เสียง & ประชุม", "Voice & Meetings"),
            (["View", "มุมมอง"], "มุมมอง", "View"),
            (["Window", "หน้าต่าง"], "หน้าต่าง", "Window"),
            (["Help", "วิธีใช้", "ช่วยเหลือ"], "วิธีใช้", "Help")
        ]

        for item in mainMenu.items {
            let current = item.title
            let subTitle = item.submenu?.title ?? ""
            for entry in mapping {
                if entry.matches.contains(current) || entry.matches.contains(subTitle) {
                    let target = english ? entry.en : entry.th
                    item.title = target
                    item.submenu?.title = target
                    break
                }
            }
        }
    }
}
