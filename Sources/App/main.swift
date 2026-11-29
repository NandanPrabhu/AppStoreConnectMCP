import Vapor

var env = try Environment.detect()
try LoggingSystem.bootstrap(from: &env)
let app = try await Application.make(env)

let host = Environment.get("HOST") ?? "127.0.0.1"
app.http.server.configuration.hostname = host
app.http.server.configuration.port = Environment.get("PORT").flatMap(Int.init) ?? 8080

/// Optional bearer token. Required whenever the server listens beyond localhost.
let authToken = Environment.get("MCP_AUTH_TOKEN").flatMap { $0.isEmpty ? nil : $0 }
let isLoopback = ["127.0.0.1", "localhost", "::1"].contains(host)
if authToken == nil && !isLoopback {
    app.logger.critical("Refusing to start: HOST=\(host) is not loopback and MCP_AUTH_TOKEN is not set.")
    try await app.asyncShutdown()
    exit(1)
}
if let authToken, authToken.count < 32 {
    app.logger.warning("MCP_AUTH_TOKEN is short; use at least 32 random characters (openssl rand -hex 32).")
}

/// Extra allowed browser origins, comma-separated (e.g. https://my-client.example).
let extraOrigins = (Environment.get("ALLOWED_ORIGINS") ?? "")
    .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

let handler = MCPHandler()

// Create the App Store Connect client now, so config problems show at boot, not on the first call.
if case .failure(let error) = ascClient {
    app.logger.warning("App Store Connect not configured; tools will return this error: \(error)")
}
let encoder = JSONEncoder()

/// Rejects browser requests from unexpected origins (DNS-rebinding protection).
func originAllowed(_ req: Request) -> Bool {
    guard let origin = req.headers.first(name: .origin) else { return true }
    if extraOrigins.contains(origin) { return true }
    // Compare the parsed host exactly; a prefix match would accept http://localhost.evil.com.
    guard let url = URLComponents(string: origin), let scheme = url.scheme, let host = url.host,
          ["http", "https"].contains(scheme) else { return false }
    return ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host.lowercased())
}

/// Constant-time comparison so the token can't be guessed byte by byte from timing.
func constantTimeEqual(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    var diff = UInt8(x.count == y.count ? 0 : 1)
    for i in 0..<max(x.count, y.count) {
        diff |= (i < x.count ? x[i] : 0) ^ (i < y.count ? y[i] : 0)
    }
    return diff == 0
}

/// True when no token is configured, or the request carries the right bearer token.
func authorized(_ req: Request) -> Bool {
    guard let authToken else { return true }
    guard let given = req.headers.bearerAuthorization?.token else { return false }
    return constantTimeEqual(given, authToken)
}

func unauthorized() -> Response {
    let res = Response(status: .unauthorized)
    res.headers.replaceOrAdd(name: .wwwAuthenticate, value: "Bearer")
    return res
}

func json(_ value: some Encodable, status: HTTPStatus = .ok) throws -> Response {
    let res = Response(status: status, body: .init(data: try encoder.encode(value)))
    res.headers.contentType = .json
    return res
}

// Streamable HTTP transport (stateless, JSON responses).
app.on(.POST, "mcp", body: .collect(maxSize: "1mb")) { req async throws -> Response in
    guard originAllowed(req) else { return Response(status: .forbidden) }
    guard authorized(req) else { return unauthorized() }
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
app.get("mcp") { req in authorized(req) ? Response(status: .methodNotAllowed) : unauthorized() }

// Unauthenticated health check for hosting platforms.
app.get("healthz") { _ in "ok" }

try await app.execute()
try await app.asyncShutdown()
