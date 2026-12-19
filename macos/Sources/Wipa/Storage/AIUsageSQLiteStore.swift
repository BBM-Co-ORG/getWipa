import Foundation
import SQLite3

/// Zero-dependency native SQLite3 ledger for AIUsageEvent records.
/// Uses WAL mode for fast, crash-safe append-only inserts and indexed queries by timestamp & meeting_id.
final class AIUsageSQLiteStore {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.wipa.usage.sqlite", qos: .userInitiated)
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(databaseURL: URL) {
        let dir = databaseURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        queue.sync {
            if sqlite3_open(databaseURL.path, &db) == SQLITE_OK {
                exec("PRAGMA journal_mode = WAL;")
                exec("PRAGMA synchronous = NORMAL;")
                createSchema()
            } else {
                if let db { sqlite3_close(db) }
                db = nil
            }
        }
    }

    deinit {
        queue.sync {
            if let db {
                sqlite3_close(db)
                self.db = nil
            }
        }
    }

    // MARK: - Schema

    private func createSchema() {
        exec("""
        CREATE TABLE IF NOT EXISTS usage_events (
            id TEXT PRIMARY KEY,
            timestamp REAL NOT NULL,
            platform TEXT NOT NULL,
            feature TEXT NOT NULL,
            provider TEXT NOT NULL,
            model TEXT NOT NULL,
            billing_mode TEXT NOT NULL,
            input_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            cached_input_tokens INTEGER NOT NULL,
            audio_seconds REAL NOT NULL,
            image_count INTEGER NOT NULL,
            estimated_cost_usd REAL NOT NULL,
            estimated_savings_usd REAL NOT NULL,
            latency_ms INTEGER NOT NULL,
            status TEXT NOT NULL,
            meeting_id TEXT,
            is_estimated INTEGER NOT NULL,
            error_message TEXT
        );
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_usage_events_timestamp ON usage_events(timestamp DESC);")
        exec("CREATE INDEX IF NOT EXISTS idx_usage_events_meeting_id ON usage_events(meeting_id);")
    }

    private func exec(_ sql: String) {
        guard let db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    // MARK: - Write

    func insert(_ event: AIUsageEvent) {
        queue.sync {
            insertUnlocked(event)
        }
    }

    func insertBatch(_ events: [AIUsageEvent]) {
        guard !events.isEmpty else { return }
        queue.sync {
            exec("BEGIN IMMEDIATE TRANSACTION;")
            for event in events {
                insertUnlocked(event)
            }
            exec("COMMIT;")
        }
    }

    private func insertUnlocked(_ event: AIUsageEvent) {
        guard let db else { return }
        let sql = """
        INSERT OR REPLACE INTO usage_events (
            id, timestamp, platform, feature, provider, model, billing_mode,
            input_tokens, output_tokens, cached_input_tokens,
            audio_seconds, image_count, estimated_cost_usd, estimated_savings_usd,
            latency_ms, status, meeting_id, is_estimated, error_message
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: event.id.uuidString)
        sqlite3_bind_double(stmt, 2, event.timestamp.timeIntervalSince1970)
        bindText(stmt, index: 3, value: event.platform)
        bindText(stmt, index: 4, value: event.feature.rawValue)
        bindText(stmt, index: 5, value: event.provider)
        bindText(stmt, index: 6, value: event.model)
        bindText(stmt, index: 7, value: event.billingMode.rawValue)
        sqlite3_bind_int64(stmt, 8, Int64(event.inputTokens))
        sqlite3_bind_int64(stmt, 9, Int64(event.outputTokens))
        sqlite3_bind_int64(stmt, 10, Int64(event.cachedInputTokens))
        sqlite3_bind_double(stmt, 11, event.audioSeconds)
        sqlite3_bind_int64(stmt, 12, Int64(event.imageCount))
        sqlite3_bind_double(stmt, 13, event.estimatedCostUSD)
        sqlite3_bind_double(stmt, 14, event.estimatedSavingsUSD)
        sqlite3_bind_int64(stmt, 15, Int64(event.latencyMs))
        bindText(stmt, index: 16, value: event.status.rawValue)
        bindOptionalText(stmt, index: 17, value: event.meetingID?.uuidString)
        sqlite3_bind_int(stmt, 18, event.isEstimated ? 1 : 0)
        bindOptionalText(stmt, index: 19, value: event.errorMessage)

        sqlite3_step(stmt)
    }

    func deleteAll() {
        queue.sync {
            exec("DELETE FROM usage_events;")
            exec("VACUUM;")
        }
    }

    // MARK: - Read

    func totalCount() -> Int {
        queue.sync {
            guard let db else { return 0 }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM usage_events;", -1, &stmt, nil) == SQLITE_OK else {
                return 0
            }
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                return Int(sqlite3_column_int64(stmt, 0))
            }
            return 0
        }
    }

    /// Fetches usage events ordered by timestamp descending (newest first).
    func fetchEvents(since: Date? = nil, meetingID: UUID? = nil, limit: Int? = nil) -> [AIUsageEvent] {
        queue.sync {
            guard let db else { return [] }
            var clauses: [String] = []
            if since != nil { clauses.append("timestamp >= ?") }
            if meetingID != nil { clauses.append("meeting_id = ?") }

            var sql = """
            SELECT id, timestamp, platform, feature, provider, model, billing_mode,
                   input_tokens, output_tokens, cached_input_tokens,
                   audio_seconds, image_count, estimated_cost_usd, estimated_savings_usd,
                   latency_ms, status, meeting_id, is_estimated, error_message
            FROM usage_events
            """
            if !clauses.isEmpty {
                sql += " WHERE " + clauses.joined(separator: " AND ")
            }
            sql += " ORDER BY timestamp DESC"
            if let limit, limit > 0 {
                sql += " LIMIT \(limit)"
            }
            sql += ";"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            var bindIdx: Int32 = 1
            if let since {
                sqlite3_bind_double(stmt, bindIdx, since.timeIntervalSince1970)
                bindIdx += 1
            }
            if let meetingID {
                bindText(stmt, index: bindIdx, value: meetingID.uuidString)
                bindIdx += 1
            }

            var results: [AIUsageEvent] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let event = decodeRow(stmt) {
                    results.append(event)
                }
            }
            return results
        }
    }

    // MARK: - Bind & Decode Helpers

    private func bindText(_ stmt: OpaquePointer?, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
        if let value {
            bindText(stmt, index: index, value: value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func colString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    private func colOptionalString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    private func decodeRow(_ stmt: OpaquePointer?) -> AIUsageEvent? {
        let idStr = colString(stmt, 0)
        guard let id = UUID(uuidString: idStr) else { return nil }
        let ts = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
        let platform = colString(stmt, 2)
        let feature = AIFeatureType(rawValue: colString(stmt, 3)) ?? .quickDictate
        let provider = colString(stmt, 4)
        let model = colString(stmt, 5)
        let billingMode = AIBillingMode(rawValue: colString(stmt, 6)) ?? AIBillingMode.infer(for: provider)
        let inputTokens = Int(sqlite3_column_int64(stmt, 7))
        let outputTokens = Int(sqlite3_column_int64(stmt, 8))
        let cachedInputTokens = Int(sqlite3_column_int64(stmt, 9))
        let audioSeconds = sqlite3_column_double(stmt, 10)
        let imageCount = Int(sqlite3_column_int64(stmt, 11))
        let costUSD = sqlite3_column_double(stmt, 12)
        let savingsUSD = sqlite3_column_double(stmt, 13)
        let latencyMs = Int(sqlite3_column_int64(stmt, 14))
        let status = AIUsageStatus(rawValue: colString(stmt, 15)) ?? .success
        let meetingID = colOptionalString(stmt, 16).flatMap { UUID(uuidString: $0) }
        let isEstimated = sqlite3_column_int(stmt, 17) != 0
        let errorMessage = colOptionalString(stmt, 18)

        return AIUsageEvent(
            id: id,
            timestamp: ts,
            platform: platform,
            feature: feature,
            provider: provider,
            model: model,
            billingMode: billingMode,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cachedInputTokens: cachedInputTokens,
            audioSeconds: audioSeconds,
            imageCount: imageCount,
            estimatedCostUSD: costUSD,
            estimatedSavingsUSD: savingsUSD,
            latencyMs: latencyMs,
            status: status,
            meetingID: meetingID,
            isEstimated: isEstimated,
            errorMessage: errorMessage
        )
    }
}
