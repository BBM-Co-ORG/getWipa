import Foundation
import os.log

@MainActor
final class WipaLogger: ObservableObject {
    static let shared = WipaLogger()

    @Published var recentLines: [String] = []
    let logFileURL: URL

    private let osLog = OSLog(subsystem: "com.wipa.macos", category: "Wipa")
    private let dateFormatter: DateFormatter
    private let maxInMemoryLines = 250
    private let maxFileSizeBytes: UInt64 = 1_500_000

    private init() {
        let logsDir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs/Wipa", isDirectory: true)
        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        self.logFileURL = logsDir.appendingPathComponent("wipa.log")

        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        self.dateFormatter = df

        loadExistingTail()
    }

    func info(_ category: String, _ message: String) {
        append(level: "INFO", category: category, message: message, osType: .info)
    }

    func warning(_ category: String, _ message: String) {
        append(level: "WARN", category: category, message: message, osType: .default)
    }

    func error(_ category: String, _ message: String) {
        append(level: "ERROR", category: category, message: message, osType: .error)
    }

    func clear() {
        recentLines = []
        try? "".write(to: logFileURL, atomically: true, encoding: .utf8)
        info("Logger", "ล้างประวัติ Log เรียบร้อยแล้ว")
    }

    func allRecentText() -> String {
        recentLines.joined(separator: "\n")
    }

    private func append(level: String, category: String, message: String, osType: OSLogType) {
        let ts = dateFormatter.string(from: Date())
        let line = "[\(ts)] [\(level)] [\(category)] \(message)"

        os_log("%{public}@", log: osLog, type: osType, line)

        recentLines.append(line)
        if recentLines.count > maxInMemoryLines {
            recentLines.removeFirst(recentLines.count - maxInMemoryLines)
        }

        writeLineToDisk(line + "\n")
    }

    private func writeLineToDisk(_ line: String) {
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: logFileURL.path),
           let size = attrs[.size] as? UInt64,
           size > maxFileSizeBytes {
            let backup = logFileURL.deletingLastPathComponent().appendingPathComponent("wipa.prev.log")
            try? fm.removeItem(at: backup)
            try? fm.moveItem(at: logFileURL, to: backup)
        }

        guard let data = line.data(using: .utf8) else { return }
        if fm.fileExists(atPath: logFileURL.path),
           let handle = try? FileHandle(forWritingTo: logFileURL) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: logFileURL, options: .atomic)
        }
    }

    private func loadExistingTail() {
        guard let content = try? String(contentsOf: logFileURL, encoding: .utf8) else { return }
        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        recentLines = Array(lines.suffix(maxInMemoryLines))
    }
}
