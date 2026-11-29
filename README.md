# App Store Connect MCP Server (Swift + Vapor)

Ask an AI assistant about your apps in plain English, and get real answers from App Store Connect.

> “When do my TestFlight builds expire?”
> “What’s the status of my App Store version?”
> “Any 1-star reviews this week?”

This is a small [Model Context Protocol (MCP)](https://modelcontextprotocol.io) server written in **Swift** on the **[Vapor](https://vapor.codes)** web framework. It gives AI clients such as Claude Code, Claude Desktop or Cursor a set of read-only tools backed by the [App Store Connect API](https://developer.apple.com/documentation/appstoreconnectapi).

- **Pure Swift, about 400 lines**: no MCP SDK, so the whole protocol is easy to read.
- **Streamable HTTP transport**: one `POST /mcp` route.
- **Secure by default**: listens on localhost only, checks the Origin header, keeps the key on disk, read-only tools.
- **Light**: about 13 MB of RAM and about 1 ms of server overhead per request.

---

## Tools

| Tool | What it does | Arguments |
|---|---|---|
| `list_apps` | Lists apps in your account (name, bundle ID, SKU) | `limit?` |
| `list_builds` | Recent builds, newest first, with processing state and expiry | `app_id`, `limit?` |
| `list_app_store_versions` | App Store versions and their review or release state | `app_id`, `limit?` |
| `list_customer_reviews` | Recent customer reviews, newest first | `app_id`, `limit?`, `rating?`, `territory?` |
| `list_beta_groups` | TestFlight beta groups | `app_id`, `limit?` |
| `asc_get` | Read-only GET of any `/v1/` or `/v2/` API path | `path`, `query?` |

Every tool only reads data, so nothing in your account is ever changed.

---

## Quick start

### 1. Requirements

- macOS 13+ (or Linux) with **Swift 5.9+**
- An **App Store Connect API key** (see [docs/APP_STORE_CONNECT.md](docs/APP_STORE_CONNECT.md))

### 2. Build

```bash
swift build
```

If `swift build` fails with C++ header errors (`'memory' file not found`) or a toolchain/SDK mismatch, use the included workaround script:

```bash
./build.sh
```

### 3. Store your key safely

```bash
mkdir -p ~/.appstoreconnect && chmod 700 ~/.appstoreconnect
mv ~/Downloads/AuthKey_XXXXXXXXXX.p8 ~/.appstoreconnect/
chmod 600 ~/.appstoreconnect/AuthKey_*.p8
```

### 4. Run

```bash
ASC_KEY_ID=XXXXXXXXXX \
ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx \
ASC_PRIVATE_KEY_PATH=~/.appstoreconnect/AuthKey_XXXXXXXXXX.p8 \
.build/debug/App serve
```

You should see:

```
[ NOTICE ] Server started on http://127.0.0.1:8080
```

### 5. Connect an AI client

**Claude Code**

```bash
claude mcp add --transport http app-store-connect http://localhost:8080/mcp
```

Start `claude`, run `/mcp` to check the server is connected, then ask:
*“What apps do I have on App Store Connect?”*

**MCP Inspector** (to try the tools by hand)

```bash
npx @modelcontextprotocol/inspector
```

Choose **Streamable HTTP** and enter `http://localhost:8080/mcp`.

**curl**

```bash
curl -s -X POST localhost:8080/mcp \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_apps","arguments":{}}}'
```

---

## Configuration

| Variable | Required | Description |
|---|---|---|
| `ASC_KEY_ID` | yes | 10-character API key ID |
| `ASC_ISSUER_ID` | yes | Issuer ID (UUID) from the API keys page |
| `ASC_PRIVATE_KEY_PATH` | one of these two | Path to your `AuthKey_XXXX.p8` file |
| `ASC_PRIVATE_KEY` | one of these two | The PEM contents, for CI or secret managers |
| `HOST` | no | Bind address (default `127.0.0.1`) |
| `PORT` | no | Port (default `8080`) |
| `MCP_AUTH_TOKEN` | if `HOST` isn't loopback | Bearer token clients must send. The server refuses to start off-localhost without it |
| `ALLOWED_ORIGINS` | no | Extra browser origins, comma-separated, exact match |
| `MCP_CALL_LOG` | no | Tool-call log path (default `tool-calls.jsonl`), or `off` |

The server starts without credentials too. The tools then return a clear “not configured” message, which is handy for testing the MCP connection on its own.

---

## Project layout

```
Sources/App/
├── main.swift                    # Vapor app + POST /mcp route (HTTP layer)
├── JSONRPC.swift                 # JSON-RPC request/response/error types
├── JSONValue.swift               # Dynamic JSON value (Codable)
├── MCPHandler.swift              # MCP methods: initialize, ping, tools/list, tools/call
├── Tools.swift                   # Tool definitions and handlers
├── AppStoreConnectClient.swift   # ES256 JWT signing + App Store Connect requests
└── CallLog.swift                 # One JSON line per tool call (tool-calls.jsonl)
```

## Documentation

- [Architecture](docs/ARCHITECTURE.md): how a request flows through the server
- [App Store Connect setup](docs/APP_STORE_CONNECT.md): creating and protecting your API key
- [Adding a tool](docs/ADDING_TOOLS.md): extending the server step by step
- [Security](docs/SECURITY.md): the threat model and safe defaults

---

## Security notes

- The server binds to **127.0.0.1** by default. To expose it, set `MCP_AUTH_TOKEN` and serve it over HTTPS; it refuses to start on a non-loopback `HOST` without a token. See [docs/SECURITY.md](docs/SECURITY.md) and [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).
- Never commit your `.p8` file. `.gitignore` already blocks `*.p8` and `.env`.
- Use a **Developer**-role key. The tools only read data.

## License

MIT

## Deployment

See [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) for bearer-token auth, Docker and Cloud Run.
