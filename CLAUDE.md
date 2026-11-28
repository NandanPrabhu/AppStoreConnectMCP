# CLAUDE.md

Guidance for AI coding agents working in this repository.

## What this is

A Model Context Protocol (MCP) server in Swift on Vapor 4. It exposes read-only App Store Connect API tools over the **Streamable HTTP** transport at `POST /mcp`. It does **not** use the MCP Swift SDK: the JSON-RPC and MCP handling is hand-written and lives in `Sources/App/`.

## Commands

- Build: `./build.sh`. Plain `swift build` may work on machines with a healthy Xcode/CLT setup. `build.sh` works around missing libc++ headers and a swiftly toolchain/SDK mismatch by using `/usr/bin/swift` with an explicit `-isystem` path.
- Run: `.build/debug/App serve` (needs `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_PATH` for real data).
- Smoke test:
  `curl -s -X POST localhost:8080/mcp -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'`
- Interactive testing: `npx @modelcontextprotocol/inspector` → Streamable HTTP → `http://localhost:8080/mcp`.

## Architecture (top to bottom)

1. `main.swift`: Vapor setup, Origin check, decode `RPCRequest`, notifications (no `id`) → `202`, encode `RPCResponse`. `GET /mcp` → `405` (no server-initiated SSE stream).
2. `MCPHandler.swift`: switch on `method`: `initialize`, `ping`, `tools/list`, `tools/call`. Unknown method → JSON-RPC `-32601`.
3. `Tools.swift`: `ToolRegistry.all` is an array of `MCPTool` (name, description, JSON Schema, async handler returning `String`). `summarize()` flattens JSON:API responses to `{id, type, ...attributes}`.
4. `AppStoreConnectClient.swift`: an `actor`. It signs an ES256 JWT with swift-crypto `P256` (15-minute expiry, cached) and does `GET` requests to `https://api.appstoreconnect.apple.com`.

## Conventions

- **Tools are read-only.** Only add `GET` calls unless the user explicitly asks for write tools. If you add any, gate them behind a clear opt-in (env var), document them, and give them obvious names (`create_*`, `update_*`).
- **Tool errors go in the result, not the protocol.** Throw from a handler. `MCPHandler` turns any error into `{"isError": true, "content": [...]}` so the model can read it and retry. Use `RPCError.invalidParams` for bad arguments.
- **Keep responses small.** Always pass `fields[...]` to App Store Connect and a sensible default `limit`, and run results through `summarize()`. Tool output costs tokens.
- **Descriptions matter.** The model picks tools only from `description` and `inputSchema`. Write them in plain language and say when to use the tool.
- `JSONValue` supports literals: `["type": "object", "properties": [:]]`.
- Swift tools version 5.9 (Swift 5 language mode). Don’t raise it without fixing strict-concurrency errors.

## Security rules

- Never read, print, log or commit the `.p8` private key or any credential. Credentials come only from environment variables.
- Keep the default bind address `127.0.0.1`. Don’t weaken `originAllowed`.
- `asc_get` must keep rejecting paths that don’t start with `/v1/` or `/v2/`, or that contain `..`.

## Adding a tool

See `docs/ADDING_TOOLS.md`. In short: append an `MCPTool` to `ToolRegistry.all`, build, then check it with `tools/list` and a `tools/call` curl request.
