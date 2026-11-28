import Foundation

/// Implements the MCP methods on top of JSON-RPC.
struct MCPHandler {
    static let protocolVersion = "2025-06-18"

    func handle(_ req: RPCRequest) async throws -> JSONValue {
        switch req.method {
        case "initialize":
            let clientVersion = req.params?["protocolVersion"]?.string ?? Self.protocolVersion
            return [
                "protocolVersion": .string(clientVersion),
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "app-store-connect-mcp", "version": "1.0.0"],
            ]
        case "ping":
            return [:]
        case "tools/list":
            return ["tools": .array(ToolRegistry.all.map(\.listing))]
        case "tools/call":
            guard let name = req.params?["name"]?.string else {
                throw RPCError.invalidParams("Missing tool name")
            }
            guard let tool = ToolRegistry.find(name) else {
                throw RPCError.invalidParams("Unknown tool: \(name)")
            }
            let args = req.params?["arguments"] ?? [:]
            let start = Date()
            func elapsed() -> Int { Int(Date().timeIntervalSince(start) * 1000) }
            do {
                let text = try await tool.handler(args)
                await CallLog.shared.record(tool: name, arguments: args, isError: false, message: nil, durationMs: elapsed())
                return ["content": [["type": "text", "text": .string(text)]], "isError": false]
            } catch {
                // Tool-level failures are reported in the result so the model can see them.
                let message = (error as? RPCError)?.message ?? String(describing: error)
                await CallLog.shared.record(tool: name, arguments: args, isError: true, message: message, durationMs: elapsed())
                return ["content": [["type": "text", "text": .string(message)]], "isError": true]
            }
        default:
            throw RPCError.methodNotFound(req.method)
        }
    }
}
