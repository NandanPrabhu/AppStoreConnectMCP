# Security

## What’s protected

The App Store Connect private key (`.p8`). Anyone holding it can call the API as your team, within the key’s role.

## Defaults

| Control | Where |
|---|---|
| Binds to `127.0.0.1` only | `main.swift` (`HOST`) |
| Rejects unexpected browser `Origin`s (DNS-rebinding protection) | `originAllowed` in `main.swift` |
| Key read from disk/env, never sent to the AI client | `AppStoreConnectClient.Config` |
| Short-lived JWTs (15 min) | `AppStoreConnectClient.token()` |
| Read-only tools, `GET` only | `Tools.swift` |
| `asc_get` limited to `/v1/` and `/v2/`, no `..` | `Tools.swift` |
| `*.p8` and `.env` git-ignored | `.gitignore` |

## Before exposing it beyond localhost

The server has **no authentication of its own**. Before binding to anything other than `127.0.0.1`:

1. Put it behind HTTPS (a reverse proxy or a platform TLS terminator).
2. Add authentication. The MCP spec uses OAuth 2.1, with the server acting as a resource server that validates bearer tokens. Vapor middleware is a natural place for this.
3. Restrict `originAllowed` to your real client origins.
4. Use a dedicated, least-privilege API key and rotate it regularly.

## Reporting

If you find a security issue, please open a private security advisory on GitHub rather than a public issue.
