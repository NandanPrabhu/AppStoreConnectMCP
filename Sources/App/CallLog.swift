import Foundation

/// Appends one JSON line per tool call, so you can measure how often the model
/// hits errors and whether it recovers. Arguments never contain credentials.
/// Path: MCP_CALL_LOG env var, default `tool-calls.jsonl`. Set MCP_CALL_LOG=off to disable.
actor CallLog {
    static let shared = CallLog()
    private let url: URL?
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    init() {
        let path = ProcessInfo.processInfo.environment["MCP_CALL_LOG"] ?? "tool-calls.jsonl"
        url = path == "off" ? nil : URL(fileURLWithPath: path)
    }

    func record(tool: String, arguments: JSONValue, isError: Bool, message: String?, durationMs: Int) {
        guard let url else { return }
        var entry: [String: JSONValue] = [
            "ts": .string(ISO8601DateFormatter().string(from: Date())),
            "tool": .string(tool),
            "arguments": arguments,
            "isError": .bool(isError),
            "durationMs": .number(Double(durationMs)),
        ]
        if let message { entry["error"] = .string(String(message.prefix(300))) }
        guard var line = try? encoder.encode(JSONValue.object(entry)) else { return }
        line.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line)
        } else {
            try? line.write(to: url)
        }
        print("[tool] \(tool) \(isError ? "ERROR: \(message ?? "")" : "ok") \(durationMs)ms")
    }
}
