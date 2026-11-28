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
| Bearer token, required off-localhost | `authorized` in `main.swift` |

## Before exposing it beyond localhost

The server supports a static bearer token (`MCP_AUTH_TOKEN`) and refuses to start on a non-loopback `HOST` without one. Before exposing it:

1. Put it behind HTTPS (a reverse proxy or a platform TLS terminator).
2. Set `MCP_AUTH_TOKEN` to 32+ random bytes. For multi-user or claude.ai connectors, the MCP spec's OAuth 2.1 flow would replace this.
3. Only add trusted origins via `ALLOWED_ORIGINS`.
4. Use a dedicated, least-privilege API key and rotate it regularly.

See `DEPLOYMENT.md`.

## Reporting

If you find a security issue, please open a private security advisory on GitHub rather than a public issue.
