import Vapor

var env = try Environment.detect()
try LoggingSystem.bootstrap(from: &env)
let app = try await Application.make(env)

app.http.server.configuration.hostname = Environment.get("HOST") ?? "127.0.0.1"
app.http.server.configuration.port = Environment.get("PORT").flatMap(Int.init) ?? 8080

let handler = MCPHandler()
let encoder = JSONEncoder()

/// Rejects browser requests from unexpected origins (DNS-rebinding protection).
func originAllowed(_ req: Request) -> Bool {
    guard let origin = req.headers.first(name: .origin) else { return true }
    return origin.hasPrefix("http://localhost") || origin.hasPrefix("http://127.0.0.1")
}

func json(_ value: some Encodable, status: HTTPStatus = .ok) throws -> Response {
    let res = Response(status: status, body: .init(data: try encoder.encode(value)))
    res.headers.contentType = .json
    return res
}

// Streamable HTTP transport (stateless, JSON responses).
app.on(.POST, "mcp", body: .collect(maxSize: "1mb")) { req async throws -> Response in
    guard originAllowed(req) else { return Response(status: .forbidden) }
    guard let data = req.body.data.map({ Data(buffer: $0) }),
          let rpc = try? JSONDecoder().decode(RPCRequest.self, from: data) else {
        return try json(RPCResponse(id: .null, error: .parseError), status: .badRequest)
    }

    // Notifications (no id) get 202 Accepted with no body.
    guard let id = rpc.id else { return Response(status: .accepted) }

    do {
        return try json(RPCResponse(id: id, result: try await handler.handle(rpc)))
    } catch let e as RPCError {
        return try json(RPCResponse(id: id, error: e))
    }
}

// This server doesn't push server-initiated messages, so no SSE stream on GET.
app.get("mcp") { _ in Response(status: .methodNotAllowed) }

try await app.execute()
try await app.asyncShutdown()
