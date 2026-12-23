import Foundation

/// Thread-safe, debounced atomic JSON file persistence helper shared by independent feature stores.
@MainActor
final class JSONFilePersistence {
    let baseDirectory: URL

    private struct PendingSave {
        let workItem: DispatchWorkItem
        let performWrite: @Sendable () -> Void
    }

    private let decoder: JSONDecoder
    private let saveQueue: DispatchQueue
    private var pendingSaves: [String: PendingSave] = [:]
    private let debounceInterval: TimeInterval

    init(
        baseDirectory: URL,
        queueLabel: String = "com.wipa.store.save",
        debounceInterval: TimeInterval = 0.35
    ) {
        self.baseDirectory = baseDirectory
        self.saveQueue = DispatchQueue(label: queueLabel, qos: .utility)
        self.debounceInterval = debounceInterval

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    func load<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = baseDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    func scheduleSave<T: Encodable & Sendable>(_ value: T, to filename: String) {
        let url = baseDirectory.appendingPathComponent(filename)
        pendingSaves[filename]?.workItem.cancel()
        let writeAction: @Sendable () -> Void = {
            let localEncoder = JSONEncoder()
            localEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            localEncoder.dateEncodingStrategy = .iso8601
            if let data = try? localEncoder.encode(value) {
                try? data.write(to: url, options: .atomic)
            }
        }
        let workItem = DispatchWorkItem(block: writeAction)
        pendingSaves[filename] = PendingSave(workItem: workItem, performWrite: writeAction)
        saveQueue.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
    }

    func flushPendingSaves() {
        let items = pendingSaves
        pendingSaves.removeAll()
        for (_, pending) in items {
            pending.workItem.cancel()
            saveQueue.sync {
                pending.performWrite()
            }
        }
    }
}
