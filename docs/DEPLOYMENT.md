# Deployment

## Authentication

Set `MCP_AUTH_TOKEN` and every request to `/mcp` must carry `Authorization: Bearer <token>`.

```bash
openssl rand -hex 32   # generate a token
```

- If `HOST` is not loopback (`127.0.0.1`, `localhost`, `::1`) and no token is set, the server **refuses to start**.
- The token is compared in constant time. Wrong or missing tokens get `401` with `WWW-Authenticate: Bearer`.
- `GET /healthz` is unauthenticated and returns `ok`, for platform health checks.
- `ALLOWED_ORIGINS` (comma-separated) adds browser origins beyond localhost.

## Docker

```bash
docker build -t asc-mcp .
docker run --rm -p 8080:8080 \
  -e MCP_AUTH_TOKEN="$TOKEN" \
  -e ASC_KEY_ID=... -e ASC_ISSUER_ID=... \
  -e ASC_PRIVATE_KEY="$(cat ~/.appstoreconnect/AuthKey_XXXX.p8)" \
  asc-mcp
```

The image sets `HOST=0.0.0.0`, `PORT=8080`, `MCP_CALL_LOG=off`, and runs as a non-root user. The `.p8` is never copied into the image (`.dockerignore`).

## Google Cloud Run

```bash
gcloud secrets create asc-private-key --data-file=$HOME/.appstoreconnect/AuthKey_XXXX.p8
printf %s "$TOKEN" | gcloud secrets create mcp-auth-token --data-file=-

gcloud run deploy asc-mcp --source . --region us-central1 --allow-unauthenticated \
  --set-env-vars ASC_KEY_ID=...,ASC_ISSUER_ID=... \
  --set-secrets ASC_PRIVATE_KEY=asc-private-key:latest,MCP_AUTH_TOKEN=mcp-auth-token:latest
```

`--allow-unauthenticated` only skips Google's IAM check; the bearer token still protects `/mcp`. Cloud Run sets `PORT` itself.

## Connect a client

```bash
claude mcp add --transport http appstore https://YOUR-URL/mcp --header "Authorization: Bearer $TOKEN"
```

## Checklist

- [ ] Dedicated, Developer-role API key just for this deployment
- [ ] Token of 32+ random bytes, stored as a platform secret
- [ ] HTTPS only (Cloud Run, Fly.io and Render provide it)
- [ ] Rotate the token and key if either may have leaked
