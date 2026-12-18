import XCTest
@testable import Wipa

final class WipaCoreTests: XCTestCase {

    // MARK: - MCP Server Localhost Security

    func testMCPAllowedLocalHosts() {
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("127.0.0.1"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("127.0.0.1:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("localhost"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("localhost:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("[::1]:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("[::1]"))

        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost(""))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("evil.com:38490"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("127.0.0.1.evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("localhost.evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("192.168.1.10:38490"))
    }

    func testMCPAllowedLocalOrigins() {
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("http://127.0.0.1:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("http://localhost:3000"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("https://localhost:8443"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("http://[::1]:38490"))

        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("https://evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("http://localhost.evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("null"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("file:///etc/passwd"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("javascript:alert(1)"))
    }

    // MARK: - Simple Settings Presets & First-Run Defaults

    func testFirstRunDefaultsAreSafe() {
        let defaults = AppSettings()
        XCTAssertEqual(defaults.provider, .onDevice)
        XCTAssertEqual(defaults.asrEngine, .auto)
        XCTAssertEqual(defaults.dictationPolishSpeed, .fast)
        XCTAssertEqual(defaults.holdToTalkKey, .rightOption)
    }

    func testFastestPresetUsesAutoASRFallback() {
        var settings = AppSettings()
        SimpleSettingsPreset.fastest.apply(to: &settings, preferredCloudOrCLIProvider: .gemini)

        XCTAssertEqual(settings.provider, .gemini)
        XCTAssertEqual(settings.asrEngine, .auto)
        XCTAssertEqual(settings.openThaiASRLatency, .ultraFast80)
        XCTAssertEqual(settings.slideOCREngine, .appleVision)
        XCTAssertEqual(settings.dictationPolishSpeed, .fast)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: settings), .fastest)
    }

    func testBalancedAndLocalPrivatePresetsRoundTrip() {
        var balanced = AppSettings()
        SimpleSettingsPreset.balanced.apply(to: &balanced, preferredCloudOrCLIProvider: .gemini)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: balanced), .balanced)

        var local = AppSettings()
        SimpleSettingsPreset.localPrivate.apply(to: &local)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: local), .localPrivate)
        XCTAssertEqual(local.provider, .openThai)
        XCTAssertEqual(local.asrEngine, .auto)
    }

    // MARK: - Fast Polish Local Bypass

    @MainActor
    func testFastLocalPolishEligibility() {
        let ai = AIService.shared
        XCTAssertTrue(ai.canFastLocalPolish(rawText: "ลองแบบสั้น ๆ", style: .natural))
        XCTAssertTrue(ai.canFastLocalPolish(rawText: "ทำเลย", style: .aiPrompt))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "เอ้ย ไม่ใช่ เปลี่ยนเป็นพรุ่งนี้", style: .natural))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "สวัสดีครับ", style: .formal))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: String(repeating: "ก", count: 80), style: .natural))
    }
}
