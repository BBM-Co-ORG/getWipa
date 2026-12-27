import Foundation
import Network

/// Zero-dependency Local MCP Server (Model Context Protocol over Streamable HTTP JSON-RPC 2.0)
/// bound strictly to 127.0.0.1 for local AI clients (Claude Desktop, Cursor, etc.).
@MainActor
final class WipaMCPServerService: ObservableObject {
    static let shared = WipaMCPServerService()

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var lastError: String? = nil
    @Published private(set) var activeEndpointURL: String = "http://127.0.0.1:38490/mcp"

    private var listener: NWListener?
    private var activePort: Int = 38490
    private let networkQueue = DispatchQueue(label: "com.wipa.mcp.network", qos: .userInitiated)
    private let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private init() {}

    // MARK: - Lifecycle

    func startIfEnabled(settings: AppSettings) {
        let port = validatedPort(settings.mcpServerPort)
        activeEndpointURL = "http://127.0.0.1:\(port)/mcp"

        guard settings.mcpServerEnabled else {
            stop()
            return
        }

        if listener != nil, isRunning, activePort == port {
            return
        }

        start(port: port)
    }

    func restart(settings: AppSettings) {
        stop()
        startIfEnabled(settings: settings)
    }

    func stop() {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    private func start(port: Int) {
        stop()
        lastError = nil
        activePort = port
        activeEndpointURL = "http://127.0.0.1:\(port)/mcp"

        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            lastError = "Invalid port: \(port)"
            WipaLogger.shared.error("MCP", "Invalid port: \(port)")
            return
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.acceptLocalOnly = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: nwPort
        )

        do {
            let newListener = try NWListener(using: parameters)
            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.listener === newListener else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastError = nil
                        WipaLogger.shared.info("MCP", "Listening on http://127.0.0.1:\(port)/mcp")
                    case .failed(let error):
                        self.isRunning = false
                        self.lastError = error.localizedDescription
                        WipaLogger.shared.error("MCP", "Listener failed: \(error.localizedDescription)")
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                self.handleIncomingConnection(connection)
            }

            listener = newListener
            newListener.start(queue: networkQueue)
        } catch {
            isRunning = false
            lastError = error.localizedDescription
            WipaLogger.shared.error("MCP", "Failed to start NWListener: \(error.localizedDescription)")
        }
    }

    private func validatedPort(_ raw: Int) -> Int {
        (1024...65535).contains(raw) ? raw : 38490
    }

    // MARK: - HTTP/1.1 Connection Handling

    private nonisolated func handleIncomingConnection(_ connection: NWConnection) {
        connection.start(queue: networkQueue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private nonisolated func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }

            if let parsed = Self.parseHTTPRequest(from: accumulated) {
                Task { @MainActor [weak self] in
                    guard let self else {
                        connection.cancel()
                        return
                    }
                    let response = self.routeHTTPRequest(parsed)
                    self.sendHTTPResponse(response, on: connection)
                }
                return
            }

            // Guard against oversized payloads (> 4 MB)
            if accumulated.count > 4 * 1024 * 1024 {
                let tooLarge = HTTPResponsePayload(
                    statusCode: 413,
                    statusText: "Payload Too Large",
                    body: Data(#"{"error":"Payload Too Large"}"#.utf8)
                )
                sendHTTPResponse(tooLarge, on: connection)
                return
            }

            if isComplete || error != nil {
                connection.cancel()
                return
            }

            self.receiveHTTPRequest(on: connection, buffer: accumulated)
        }
    }

    private nonisolated func sendHTTPResponse(_ payload: HTTPResponsePayload, on connection: NWConnection) {
        var headerLines = [
            "HTTP/1.1 \(payload.statusCode) \(payload.statusText)",
            "Content-Type: \(payload.contentType)",
            "Content-Length: \(payload.body.count)"
        ]
        if let allowedOrigin = payload.allowedOrigin {
            headerLines.append("Access-Control-Allow-Origin: \(allowedOrigin)")
            headerLines.append("Vary: Origin")
            headerLines.append("Access-Control-Allow-Methods: GET, POST, OPTIONS")
            headerLines.append("Access-Control-Allow-Headers: Content-Type, Accept, Mcp-Session-Id")
        }
        headerLines.append("Connection: close")
        headerLines.append("")
        headerLines.append("")
        let header = headerLines.joined(separator: "\r\n")

        var raw = Data(header.utf8)
        raw.append(payload.body)

        connection.send(content: raw, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - HTTP Routing

    private func routeHTTPRequest(_ request: ParsedHTTPRequest) -> HTTPResponsePayload {
        // Defense against DNS rebinding and cross-origin browser exfiltration (MCP Streamable HTTP spec)
        if let host = request.host, !Self.isAllowedLocalHost(host) {
            WipaLogger.shared.warning("MCP", "Rejected request with disallowed Host header: \(host)")
            return HTTPResponsePayload(
                statusCode: 403,
                statusText: "Forbidden",
                body: Data(#"{"error":"Forbidden host"}"#.utf8)
            )
        }

        var allowedOrigin: String?
        if let origin = request.origin, !origin.isEmpty {
            guard Self.isAllowedLocalOrigin(origin) else {
                WipaLogger.shared.warning("MCP", "Rejected request with disallowed Origin header: \(origin)")
                return HTTPResponsePayload(
                    statusCode: 403,
                    statusText: "Forbidden",
                    body: Data(#"{"error":"Forbidden origin"}"#.utf8)
                )
            }
            allowedOrigin = origin
        }

        let pathOnly = request.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? request.path

        if request.method == "OPTIONS" {
            return HTTPResponsePayload(statusCode: 204, statusText: "No Content", body: Data(), allowedOrigin: allowedOrigin)
        }

        if request.method == "GET" && pathOnly == "/health" {
            let body = Data(#"{"status":"ok","server":"wipa-mcp"}"#.utf8)
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: body, allowedOrigin: allowedOrigin)
        }

        if request.method == "POST" && pathOnly == "/mcp" {
            let res = handleMCPPost(body: request.body)
            return HTTPResponsePayload(statusCode: res.statusCode, statusText: res.statusText, body: res.body, allowedOrigin: allowedOrigin)
        }

        if pathOnly == "/mcp" {
            let body = Data(#"{"error":"Method Not Allowed"}"#.utf8)
            return HTTPResponsePayload(statusCode: 405, statusText: "Method Not Allowed", body: body, allowedOrigin: allowedOrigin)
        }

        let body = Data(#"{"error":"Not Found"}"#.utf8)
        return HTTPResponsePayload(statusCode: 404, statusText: "Not Found", body: body, allowedOrigin: allowedOrigin)
    }

    nonisolated static func isAllowedLocalHost(_ rawHost: String) -> Bool {
        let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }
        let hostOnly: String
        if trimmed.hasPrefix("[") {
            if let closing = trimmed.firstIndex(of: "]") {
                hostOnly = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closing])
            } else {
                return false
            }
        } else {
            hostOnly = trimmed.split(separator: ":", maxSplits: 1).first.map(String.init) ?? trimmed
        }
        return hostOnly == "127.0.0.1" || hostOnly == "localhost" || hostOnly == "::1"
    }

    nonisolated static func isAllowedLocalOrigin(_ rawOrigin: String) -> Bool {
        let trimmed = rawOrigin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    // MARK: - JSON-RPC 2.0 & MCP Dispatch

    private func handleMCPPost(body: Data) -> HTTPResponsePayload {
        guard let jsonObject = try? JSONSerialization.jsonObject(with: body, options: []) as? [String: Any] else {
            let err = jsonRPCError(id: NSNull(), code: -32700, message: "Parse error: invalid JSON")
            return HTTPResponsePayload(statusCode: 400, statusText: "Bad Request", body: err)
        }

        let idValue = jsonObject["id"]
        let isNotification = (idValue == nil || idValue is NSNull)
        let responseID: Any = idValue ?? NSNull()

        guard (jsonObject["jsonrpc"] as? String) == "2.0",
              let method = jsonObject["method"] as? String else {
            let err = jsonRPCError(id: responseID, code: -32600, message: "Invalid Request")
            return HTTPResponsePayload(statusCode: 400, statusText: "Bad Request", body: err)
        }

        let params = jsonObject["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
            let result: [String: Any] = [
                "protocolVersion": "2024-11-05",
                "capabilities": [
                    "tools": [:]
                ],
                "serverInfo": [
                    "name": "wipa-mcp",
                    "version": version
                ]
            ]
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: jsonRPCResult(id: responseID, result: result))

        case "notifications/initialized":
            if isNotification {
                return HTTPResponsePayload(statusCode: 202, statusText: "Accepted", body: Data())
            }
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: jsonRPCResult(id: responseID, result: [:]))

        case "ping":
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: jsonRPCResult(id: responseID, result: [:]))

        case "tools/list":
            let result: [String: Any] = ["tools": mcpToolDefinitions()]
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: jsonRPCResult(id: responseID, result: result))

        case "tools/call":
            guard let toolName = params["name"] as? String, !toolName.isEmpty else {
                let err = jsonRPCError(id: responseID, code: -32602, message: "Missing required parameter: name")
                return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: err)
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let toolResult = executeTool(name: toolName, arguments: arguments)
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: jsonRPCResult(id: responseID, result: toolResult))

        default:
            if isNotification && method.hasPrefix("notifications/") {
                return HTTPResponsePayload(statusCode: 202, statusText: "Accepted", body: Data())
            }
            let err = jsonRPCError(id: responseID, code: -32601, message: "Method not found: \(method)")
            return HTTPResponsePayload(statusCode: 200, statusText: "OK", body: err)
        }
    }

    // MARK: - MCP Tool Definitions

    private func mcpToolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "list_meetings",
                "description": "List recorded meetings from Wipa with titles, timestamps, durations, tags, and summary overview.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "limit": [
                            "type": "integer",
                            "description": "Maximum number of meetings to return (default 20, max 100)."
                        ],
                        "query": [
                            "type": "string",
                            "description": "Optional text filter matched against meeting title, tags, or summary overview."
                        ]
                    ]
                ]
            ],
            [
                "name": "get_meeting_detail",
                "description": "Get full details of a specific Wipa meeting including AI summary, action items, transcript segments, and slide OCR text.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "meeting_id": [
                            "type": "string",
                            "description": "UUID of the meeting to retrieve."
                        ]
                    ],
                    "required": ["meeting_id"]
                ]
            ],
            [
                "name": "search_meetings",
                "description": "Search across Wipa meeting titles, AI summaries, transcripts, and slide OCR text.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "query": [
                            "type": "string",
                            "description": "Search query string."
                        ],
                        "limit": [
                            "type": "integer",
                            "description": "Maximum number of matching meetings to return (default 20, max 100)."
                        ]
                    ],
                    "required": ["query"]
                ]
            ],
            [
                "name": "list_recent_dictations",
                "description": "List recent voice dictations from Wipa including raw and polished text.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "limit": [
                            "type": "integer",
                            "description": "Maximum number of dictations to return (default 20, max 100)."
                        ]
                    ]
                ]
            ],
            [
                "name": "list_tasks",
                "description": "List tasks from the Wipa Task Board.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "include_completed": [
                            "type": "boolean",
                            "description": "Whether to include completed tasks (default false)."
                        ]
                    ]
                ]
            ]
        ]
    }

    // MARK: - MCP Tool Execution

    private func executeTool(name: String, arguments: [String: Any]) -> [String: Any] {
        switch name {
        case "list_meetings":
            return toolListMeetings(arguments: arguments)
        case "get_meeting_detail":
            return toolGetMeetingDetail(arguments: arguments)
        case "search_meetings":
            return toolSearchMeetings(arguments: arguments)
        case "list_recent_dictations":
            return toolListRecentDictations(arguments: arguments)
        case "list_tasks":
            return toolListTasks(arguments: arguments)
        default:
            return mcpTextResult(["error": "Unknown tool: \(name)"], isError: true)
        }
    }

    private func toolListMeetings(arguments: [String: Any]) -> [String: Any] {
        let limit = clampedLimit(arguments["limit"], defaultLimit: 20)
        let query = (arguments["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let sorted = WipaStore.shared.meetings.sorted { $0.createdAt > $1.createdAt }
        let filtered = sorted.filter { meeting in
            guard !query.isEmpty else { return true }
            return meeting.title.localizedCaseInsensitiveContains(query)
                || meeting.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) })
                || (meeting.summary?.overview.localizedCaseInsensitiveContains(query) ?? false)
        }

        let items: [[String: Any]] = filtered.prefix(limit).map { meeting in
            [
                "id": meeting.id.uuidString,
                "title": meeting.title,
                "createdAt": isoFormatter.string(from: meeting.createdAt),
                "durationSeconds": meeting.durationSeconds,
                "hasSummary": meeting.summary != nil,
                "overview": meeting.summary?.overview ?? "",
                "actionItemCount": meeting.summary?.actionItems.count ?? 0,
                "transcriptSegmentCount": meeting.transcript.count,
                "slideCount": meeting.slides.count,
                "tags": meeting.tags
            ]
        }

        return mcpTextResult([
            "total": filtered.count,
            "returned": items.count,
            "meetings": items
        ])
    }

    private func toolGetMeetingDetail(arguments: [String: Any]) -> [String: Any] {
        let rawID = (arguments["meeting_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawID.isEmpty, let uuid = UUID(uuidString: rawID) else {
            return mcpTextResult(["error": "Valid 'meeting_id' UUID is required."], isError: true)
        }

        guard let meeting = WipaStore.shared.meetings.first(where: { $0.id == uuid }) else {
            return mcpTextResult(["error": "Meeting not found: \(rawID)"], isError: true)
        }

        var summaryPayload: [String: Any] = [:]
        if let summary = meeting.summary {
            let actionItems: [[String: Any]] = summary.actionItems.map { item in
                [
                    "id": item.id.uuidString,
                    "title": item.title,
                    "owner": item.owner,
                    "dueDate": item.dueDate,
                    "isCompleted": item.isCompleted
                ]
            }
            summaryPayload = [
                "overview": summary.overview,
                "keyPoints": summary.keyPoints,
                "decisions": summary.decisions,
                "actionItems": actionItems
            ]
        }

        let transcriptPayload: [[String: Any]] = meeting.transcript.map { seg in
            var entry: [String: Any] = [
                "speaker": seg.speaker,
                "timestamp": seg.timestamp,
                "text": seg.text
            ]
            if let translated = seg.translatedText, !translated.isEmpty {
                entry["translatedText"] = translated
            }
            if let track = seg.sourceTrack, !track.isEmpty {
                entry["sourceTrack"] = track
            }
            return entry
        }

        let slidesPayload: [[String: Any]] = meeting.slides.map { slide in
            [
                "timestamp": slide.timestamp,
                "caption": slide.caption,
                "ocrText": slide.ocrText
            ]
        }

        var payload: [String: Any] = [
            "id": meeting.id.uuidString,
            "title": meeting.title,
            "createdAt": isoFormatter.string(from: meeting.createdAt),
            "durationSeconds": meeting.durationSeconds,
            "tags": meeting.tags,
            "summary": summaryPayload.isEmpty ? NSNull() : summaryPayload,
            "transcript": transcriptPayload,
            "slides": slidesPayload
        ]
        if transcriptPayload.isEmpty && !meeting.fullTranscriptText.isEmpty {
            payload["fullTranscriptText"] = meeting.fullTranscriptText
        }

        return mcpTextResult(payload)
    }

    private func toolSearchMeetings(arguments: [String: Any]) -> [String: Any] {
        let query = (arguments["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return mcpTextResult(["error": "Non-empty 'query' parameter is required."], isError: true)
        }
        let limit = clampedLimit(arguments["limit"], defaultLimit: 20)

        let sorted = WipaStore.shared.meetings.sorted { $0.createdAt > $1.createdAt }
        var matches: [[String: Any]] = []

        for meeting in sorted {
            var matchedIn: [String] = []
            var snippet = ""

            if meeting.title.localizedCaseInsensitiveContains(query) {
                matchedIn.append("title")
                snippet = meeting.title
            }

            if let summary = meeting.summary {
                let summaryTexts = [summary.overview] + summary.keyPoints + summary.decisions
                if let hit = summaryTexts.first(where: { $0.localizedCaseInsensitiveContains(query) }) {
                    matchedIn.append("summary")
                    if snippet.isEmpty { snippet = Self.excerpt(around: query, in: hit) }
                }
            }

            if let segHit = meeting.transcript.first(where: {
                $0.text.localizedCaseInsensitiveContains(query) || $0.speaker.localizedCaseInsensitiveContains(query)
            }) {
                matchedIn.append("transcript")
                if snippet.isEmpty {
                    snippet = "\(segHit.speaker) [\(segHit.timestamp)]: \(Self.excerpt(around: query, in: segHit.text))"
                }
            } else if meeting.fullTranscriptText.localizedCaseInsensitiveContains(query) {
                matchedIn.append("transcript")
                if snippet.isEmpty { snippet = Self.excerpt(around: query, in: meeting.fullTranscriptText) }
            }

            if let slideHit = meeting.slides.first(where: {
                $0.ocrText.localizedCaseInsensitiveContains(query) || $0.caption.localizedCaseInsensitiveContains(query)
            }) {
                matchedIn.append("slide_ocr")
                if snippet.isEmpty {
                    let source = slideHit.ocrText.localizedCaseInsensitiveContains(query) ? slideHit.ocrText : slideHit.caption
                    snippet = Self.excerpt(around: query, in: source)
                }
            }

            if !matchedIn.isEmpty {
                matches.append([
                    "id": meeting.id.uuidString,
                    "title": meeting.title,
                    "createdAt": isoFormatter.string(from: meeting.createdAt),
                    "durationSeconds": meeting.durationSeconds,
                    "matchedIn": matchedIn,
                    "snippet": snippet
                ])
                if matches.count >= limit { break }
            }
        }

        return mcpTextResult([
            "query": query,
            "returned": matches.count,
            "results": matches
        ])
    }

    private func toolListRecentDictations(arguments: [String: Any]) -> [String: Any] {
        let limit = clampedLimit(arguments["limit"], defaultLimit: 20)
        let sorted = WipaStore.shared.dictations.sorted { $0.createdAt > $1.createdAt }

        let items: [[String: Any]] = sorted.prefix(limit).map { entry in
            [
                "id": entry.id.uuidString,
                "createdAt": isoFormatter.string(from: entry.createdAt),
                "rawText": entry.rawText,
                "polishedText": entry.polishedText,
                "style": entry.style.rawValue,
                "language": entry.language.rawValue,
                "durationSeconds": entry.durationSeconds,
                "targetAppName": entry.targetAppName ?? "",
                "isVoiceCommandEdit": entry.isVoiceCommandEdit
            ]
        }

        return mcpTextResult([
            "total": sorted.count,
            "returned": items.count,
            "dictations": items
        ])
    }

    private func toolListTasks(arguments: [String: Any]) -> [String: Any] {
        let includeCompleted = (arguments["include_completed"] as? Bool) ?? false
        let filtered = WipaStore.shared.tasks
            .filter { includeCompleted || !$0.isCompleted }
            .sorted { $0.createdAt > $1.createdAt }

        let items: [[String: Any]] = filtered.map { task in
            [
                "id": task.id.uuidString,
                "title": task.title,
                "details": task.details,
                "dueDate": task.dueDate,
                "priority": task.priority.rawValue,
                "isCompleted": task.isCompleted,
                "source": task.source,
                "createdAt": isoFormatter.string(from: task.createdAt),
                "tags": task.tags,
                "groupPath": task.groupPath
            ]
        }

        return mcpTextResult([
            "includeCompleted": includeCompleted,
            "total": items.count,
            "tasks": items
        ])
    }

    // MARK: - Helpers

    private func clampedLimit(_ raw: Any?, defaultLimit: Int) -> Int {
        if let intVal = raw as? Int {
            return max(1, min(100, intVal))
        }
        if let doubleVal = raw as? Double {
            return max(1, min(100, Int(doubleVal)))
        }
        return defaultLimit
    }

    private func mcpTextResult(_ object: [String: Any], isError: Bool = false) -> [String: Any] {
        let text: String
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            text = str
        } else {
            text = "{}"
        }
        return [
            "content": [
                [
                    "type": "text",
                    "text": text
                ]
            ],
            "isError": isError
        ]
    }

    private func jsonRPCResult(id: Any, result: [String: Any]) -> Data {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "result": result
        ]
        return (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data("{}".utf8)
    }

    private func jsonRPCError(id: Any, code: Int, message: String) -> Data {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": [
                "code": code,
                "message": message
            ]
        ]
        return (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data("{}".utf8)
    }

    private static func excerpt(around query: String, in text: String, maxLength: Int = 220) -> String {
        guard text.count > maxLength else { return text }
        guard let range = text.range(of: query, options: .caseInsensitive) else {
            return String(text.prefix(maxLength)) + "…"
        }
        let startOffset = max(0, text.distance(from: text.startIndex, to: range.lowerBound) - 80)
        let startIdx = text.index(text.startIndex, offsetBy: startOffset)
        let endIdx = text.index(startIdx, offsetBy: maxLength, limitedBy: text.endIndex) ?? text.endIndex
        let prefix = startIdx > text.startIndex ? "…" : ""
        let suffix = endIdx < text.endIndex ? "…" : ""
        return prefix + String(text[startIdx..<endIdx]) + suffix
    }

    private nonisolated static func parseHTTPRequest(from data: Data) -> ParsedHTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEndRange = data.range(of: separator) else {
            return nil
        }

        let headerData = data[..<headerEndRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return nil
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        var contentLength = 0
        var hostHeader: String?
        var originHeader: String?
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "content-length" {
                contentLength = Int(value) ?? 0
            } else if key == "host" {
                hostHeader = value
            } else if key == "origin" {
                originHeader = value
            }
        }

        let bodyStart = headerEndRange.upperBound
        let availableBodyBytes = data.count - bodyStart
        guard availableBodyBytes >= contentLength else {
            return nil
        }

        let body = contentLength > 0
            ? Data(data[bodyStart..<(bodyStart + contentLength)])
            : Data()

        return ParsedHTTPRequest(method: method, path: path, host: hostHeader, origin: originHeader, body: body)
    }
}

private struct ParsedHTTPRequest: Sendable {
    let method: String
    let path: String
    let host: String?
    let origin: String?
    let body: Data
}

private struct HTTPResponsePayload: Sendable {
    let statusCode: Int
    let statusText: String
    let contentType: String = "application/json; charset=utf-8"
    let body: Data
    var allowedOrigin: String? = nil
}
