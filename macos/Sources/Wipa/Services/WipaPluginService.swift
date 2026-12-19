import Foundation
import AppKit

// MARK: - Wipa Wasm Plugin Models (ABI v1 — matches shared/schemas/plugin-manifest.schema.json)

enum WipaPluginKind: String, Codable, Sendable {
    case textTransform = "text_transform"
    case meetingExporter = "meeting_exporter"
    case assistantTool = "assistant_tool"

    var displayName: String {
        switch self {
        case .textTransform: return L10n.t("แปลงข้อความ", "Text Transform")
        case .meetingExporter: return L10n.t("ส่งออกสรุปประชุม", "Meeting Exporter")
        case .assistantTool: return L10n.t("เครื่องมือผู้ช่วย", "Assistant Tool")
        }
    }
}

struct WipaPluginCapabilities: Codable, Equatable, Sendable {
    var maxFuel: UInt64 = 5_000_000
    var maxMemoryPages: UInt32 = 32
    var allowedHosts: [String] = []

    enum CodingKeys: String, CodingKey {
        case maxFuel, maxMemoryPages, allowedHosts
    }

    init(maxFuel: UInt64 = 5_000_000, maxMemoryPages: UInt32 = 32, allowedHosts: [String] = []) {
        self.maxFuel = maxFuel
        self.maxMemoryPages = maxMemoryPages
        self.allowedHosts = allowedHosts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxFuel = try c.decodeIfPresent(UInt64.self, forKey: .maxFuel) ?? 5_000_000
        maxMemoryPages = try c.decodeIfPresent(UInt32.self, forKey: .maxMemoryPages) ?? 32
        allowedHosts = try c.decodeIfPresent([String].self, forKey: .allowedHosts) ?? []
    }
}

struct WipaPluginManifest: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var version: String
    var description: String
    var author: String
    var abiVersion: Int
    var kind: WipaPluginKind
    var entry: String
    var capabilities: WipaPluginCapabilities

    enum CodingKeys: String, CodingKey {
        case id, name, version, description, author, abiVersion, kind, entry, capabilities
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        version = try c.decode(String.self, forKey: .version)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        abiVersion = try c.decode(Int.self, forKey: .abiVersion)
        kind = try c.decode(WipaPluginKind.self, forKey: .kind)
        entry = try c.decode(String.self, forKey: .entry)
        capabilities = try c.decodeIfPresent(WipaPluginCapabilities.self, forKey: .capabilities) ?? WipaPluginCapabilities()
    }
}

struct WipaDiscoveredPlugin: Identifiable, Equatable, Sendable {
    var id: String { manifest.id }
    let manifest: WipaPluginManifest
    let directoryURL: URL
    let wasmURL: URL
    let wasmExists: Bool
    let wasmSizeBytes: UInt64
    let isBuiltInExample: Bool
}

struct WipaPluginRunResult: Codable, Equatable, Sendable {
    let ok: Bool
    let outputJson: String?
    let error: String?
    let fuelConsumed: UInt64
    let elapsedMs: UInt64
}

// MARK: - Sandboxed Wasm Plugin Discovery & Execution Service

@MainActor
final class WipaPluginService: ObservableObject {
    static let shared = WipaPluginService()

    @Published private(set) var plugins: [WipaDiscoveredPlugin] = []
    @Published private(set) var runtimeBinaryPath: String? = nil
    @Published var isRunningPluginID: String? = nil
    @Published var lastRunResultByID: [String: WipaPluginRunResult] = [:]

    let userPluginsDirectory: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.userPluginsDirectory = appSupport
            .appendingPathComponent("Wipa", isDirectory: true)
            .appendingPathComponent("Plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: userPluginsDirectory, withIntermediateDirectories: true)
        refresh()
    }

    var isRuntimeAvailable: Bool {
        runtimeBinaryPath != nil
    }

    func refresh() {
        runtimeBinaryPath = Self.locatePluginCLIBinary()
        var found: [WipaDiscoveredPlugin] = []
        var seenIDs = Set<String>()

        // 1. User-installed plugins in ~/Library/Application Support/Wipa/Plugins/
        for item in Self.scanDirectory(userPluginsDirectory, isBuiltIn: false) {
            if seenIDs.insert(item.id).inserted {
                found.append(item)
            }
        }

        // 2. Bundled / repo example plugins (shared/plugins/)
        for extraDir in Self.candidateBuiltInPluginDirs() {
            for item in Self.scanDirectory(extraDir, isBuiltIn: true) {
                if seenIDs.insert(item.id).inserted {
                    found.append(item)
                }
            }
        }

        plugins = found.sorted { $0.manifest.name < $1.manifest.name }
    }

    func openPluginsFolder() {
        try? FileManager.default.createDirectory(at: userPluginsDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(userPluginsDirectory)
    }

    func runPlugin(_ plugin: WipaDiscoveredPlugin, inputJSON: String) async -> WipaPluginRunResult {
        guard let cliPath = runtimeBinaryPath ?? Self.locatePluginCLIBinary() else {
            let err = WipaPluginRunResult(
                ok: false,
                outputJson: nil,
                error: L10n.t(
                    "ไม่พบ wipa-plugin-cli — รัน `./scripts/build-core.sh` เพื่อสร้าง Wasm Sandbox Runtime",
                    "wipa-plugin-cli not found — run `./scripts/build-core.sh` to build the Wasm Sandbox Runtime."
                ),
                fuelConsumed: 0,
                elapsedMs: 0
            )
            lastRunResultByID[plugin.id] = err
            return err
        }

        isRunningPluginID = plugin.id
        defer { isRunningPluginID = nil }

        let pluginDirPath = plugin.directoryURL.path
        let result: WipaPluginRunResult = await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: cliPath)
            proc.arguments = ["run", pluginDirPath, inputJSON]

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            do {
                try proc.run()
                proc.waitUntilExit()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                if let decoded = try? JSONDecoder().decode(WipaPluginRunResult.self, from: outData) {
                    return decoded
                }
                let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                return WipaPluginRunResult(
                    ok: false,
                    outputJson: nil,
                    error: errText.isEmpty ? "Unexpected plugin runtime output" : errText.trimmingCharacters(in: .whitespacesAndNewlines),
                    fuelConsumed: 0,
                    elapsedMs: 0
                )
            } catch {
                return WipaPluginRunResult(
                    ok: false,
                    outputJson: nil,
                    error: error.localizedDescription,
                    fuelConsumed: 0,
                    elapsedMs: 0
                )
            }
        }.value

        lastRunResultByID[plugin.id] = result
        return result
    }

    // MARK: - Discovery Helpers

    private static func scanDirectory(_ root: URL, isBuiltIn: Bool) -> [WipaDiscoveredPlugin] {
        let fm = FileManager.default
        guard let subdirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        let decoder = JSONDecoder()
        var items: [WipaDiscoveredPlugin] = []
        for dir in subdirs {
            let manifestURL = dir.appendingPathComponent("manifest.json")
            guard fm.fileExists(atPath: manifestURL.path),
                  let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? decoder.decode(WipaPluginManifest.self, from: data),
                  manifest.abiVersion == 1 else {
                continue
            }
            let wasmURL = dir.appendingPathComponent(manifest.entry)
            let attrs = try? fm.attributesOfItem(atPath: wasmURL.path)
            let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
            items.append(
                WipaDiscoveredPlugin(
                    manifest: manifest,
                    directoryURL: dir,
                    wasmURL: wasmURL,
                    wasmExists: fm.fileExists(atPath: wasmURL.path),
                    wasmSizeBytes: size,
                    isBuiltInExample: isBuiltIn
                )
            )
        }
        return items
    }

    private static func candidateBuiltInPluginDirs() -> [URL] {
        var dirs: [URL] = []
        if let resURL = Bundle.main.resourceURL {
            dirs.append(resURL.appendingPathComponent("Plugins", isDirectory: true))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        dirs.append(cwd.appendingPathComponent("shared/plugins", isDirectory: true))
        dirs.append(cwd.deletingLastPathComponent().appendingPathComponent("shared/plugins", isDirectory: true))
        return dirs
    }

    private static func locatePluginCLIBinary() -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("wipa-plugin-cli").path)
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent("shared/core/target/release/wipa-plugin-cli").path)
        candidates.append(cwd.deletingLastPathComponent().appendingPathComponent("shared/core/target/release/wipa-plugin-cli").path)
        candidates.append(cwd.appendingPathComponent("shared/core/target/debug/wipa-plugin-cli").path)
        candidates.append(cwd.deletingLastPathComponent().appendingPathComponent("shared/core/target/debug/wipa-plugin-cli").path)

        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }
}
