# Architecture

The server is four thin layers. Each one has a single job and knows nothing about the layers above it.

```
 AI client (Claude Code, Inspector, …)
        │  POST /mcp   JSON-RPC 2.0
        ▼
┌──────────────────────────────┐
│ HTTP layer        main.swift │  Vapor route, Origin check, decode/encode
└──────────────┬───────────────┘
               ▼
┌──────────────────────────────┐
│ Protocol layer MCPHandler    │  initialize · ping · tools/list · tools/call
└──────────────┬───────────────┘
               ▼
┌──────────────────────────────┐
│ Tool layer     Tools.swift   │  name + schema + handler, summarize()
└──────────────┬───────────────┘
               ▼
┌──────────────────────────────┐
│ API layer  AppStoreConnect…  │  ES256 JWT (cached), HTTPS GET
└──────────────┬───────────────┘
               ▼
   api.appstoreconnect.apple.com
```

## The MCP conversation

```
Client                                   Server
  │ initialize {protocolVersion,…}  ──►  │
  │ ◄──  {protocolVersion, capabilities: {tools}, serverInfo}
  │ notifications/initialized       ──►  │  (202, no body)
  │ tools/list                      ──►  │
  │ ◄──  {tools: [{name, description, inputSchema}, …]}
  │ tools/call {name, arguments}    ──►  │
  │ ◄──  {content: [{type: "text", text}], isError}
```

## Layers

### HTTP layer: `main.swift`

- Binds to `HOST`/`PORT` (default `127.0.0.1:8080`).
- `POST /mcp` collects up to 1 MB of body and decodes an `RPCRequest`.
  - Invalid JSON → `400` with JSON-RPC error `-32700`.
  - No `id` (a notification) → `202 Accepted`, no body.
  - Otherwise it calls `MCPHandler` and returns `RPCResponse` as `application/json`.
- `originAllowed` rejects browser requests from origins other than `localhost` or `127.0.0.1`, which protects against DNS rebinding.
- `GET /mcp` → `405`. The server never pushes messages, so it needs no SSE stream.

This is the **stateless** form of the Streamable HTTP transport: there are no sessions, and every request stands alone.

### Message types: `JSONRPC.swift`, `JSONValue.swift`

- `RPCRequest`: `jsonrpc`, `id?`, `method`, `params?`.
- `RPCResponse`: `id` plus `result` **or** `error`.
- `RPCError`: standard codes (`-32700` parse, `-32601` method not found, `-32602` invalid params).
- `JSONValue`: a `Codable` enum for arbitrary JSON, with literal support and subscripts (`args["app_id"]?.string`).

### Protocol layer: `MCPHandler.swift`

| Method | Response |
|---|---|
| `initialize` | Echoes the client’s protocol version, advertises `tools`, returns `serverInfo` |
| `ping` | `{}` |
| `tools/list` | Every tool’s `name`, `description`, `inputSchema` |
| `tools/call` | Runs the tool. Success → `isError: false`. Any thrown error → `isError: true` with the message as text |
| anything else | JSON-RPC `-32601` |

Tool failures are deliberately **not** protocol errors. Returning them as content lets the model read “`'app_id' is required`” and fix its own call.

### Tool layer: `Tools.swift`

```swift
struct MCPTool {
    let name: String
    let description: String
    let inputSchema: JSONValue          // JSON Schema
    let handler: (JSONValue) async throws -> String
}
```

`ToolRegistry.all` is the single list of tools. Handlers:

1. Check their arguments (`requireString`, `limit`).
2. Call `AppStoreConnectClient.get` with `fields[...]` to limit what Apple returns.
3. Pass the JSON:API response through `summarize()`, which flattens each item to `{id, type, ...attributes}` and keeps `nextPage`/`total`.

### API layer: `AppStoreConnectClient.swift`

- Created at startup from the environment (`Config.fromEnvironment()`; `main.swift` touches it so config problems are logged at boot). If config is missing, the error is kept and shown by each tool instead of crashing the server.
- **Auth**: an ES256 JWT.
  - Header: `{alg: ES256, kid: <key id>, typ: JWT}`
  - Payload: `{iss: <issuer id>, iat, exp: iat + 15 min, aud: "appstoreconnect-v1"}`
  - Signed with swift-crypto `P256.Signing.PrivateKey`, and the raw signature is base64url-encoded.
- The token is **cached** and regenerated 60 s before it expires. The client is an `actor`, so concurrent tool calls share it safely.
- Non-2xx responses become `ASCError.http(status, body)`, which reaches the model as a readable tool error.

## Performance (measured locally, debug build)

| Metric | Value |
|---|---|
| Idle memory | about 13 MB |
| Server overhead (`tools/list`) | about 1.4 ms |
| `list_apps` end to end | about 0.7 s (almost all of it is Apple’s API) |
| `tools/list` payload | about 2.2 KB (about 560 tokens) |

## Design decisions

- **No SDK**: the protocol surface is small, and writing it out keeps the server easy to teach and debug.
- **Stateless HTTP**: simplest to run and scale, and works behind any load balancer.
- **Read-only**: safe to hand to an autonomous agent.
- **The key stays in the server**: the AI client only ever sees API results.

## Tool-call log

`CallLog.swift` appends one JSON line per `tools/call` to `tool-calls.jsonl` (override with `MCP_CALL_LOG=/path`, or `MCP_CALL_LOG=off`). Each line has `ts`, `tool`, `arguments`, `isError`, `error` (first 300 chars) and `durationMs`. Credentials are never logged. Use it to measure how often the model hits errors and how quickly it recovers:

```bash
jq -r '[.ts, .tool, (if .isError then "ERR " + .error else "ok" end)] | @tsv' tool-calls.jsonl
```
