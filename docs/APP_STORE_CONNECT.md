# App Store Connect setup

## Create an API key

1. Sign in to [App Store Connect](https://appstoreconnect.apple.com).
2. Go to **Users and Access → Integrations → App Store Connect API → Team Keys**.
3. First time only: the **Account Holder** must click **Request Access** and accept the terms.
4. Click **Generate API Key** (or **+**).
   - **Name**: e.g. `MCP Server`
   - **Access**: **Developer** is enough. Every tool is read-only.
5. Click **Generate**.

## Collect three values

| Value | Where to find it | Example |
|---|---|---|
| Issuer ID | Top of the Team Keys page | `57246542-96fe-1a63-e053-0824d011072a` |
| Key ID | **Key ID** column next to your key | `2X9R4HXF34` |
| Private key | **Download API Key** → `AuthKey_<KeyID>.p8` | a file |

> ⚠️ **The `.p8` file can be downloaded only once.** If you lose it, revoke the key and create a new one.

## Store the key safely

```bash
mkdir -p ~/.appstoreconnect && chmod 700 ~/.appstoreconnect
mv ~/Downloads/AuthKey_*.p8 ~/.appstoreconnect/
chmod 600 ~/.appstoreconnect/AuthKey_*.p8
```

- Keep it **outside** any project folder.
- Never paste its contents into chats, issues or slides.
- For CI, put the PEM contents in a secret and pass it as `ASC_PRIVATE_KEY`.

## Rotating or revoking

If a key is exposed, revoke it right away in **Users and Access → Integrations**, then create a new one. Revoked keys stop working immediately.

## Troubleshooting

| Error | Likely cause |
|---|---|
| `App Store Connect not configured` | An env var is missing. Check `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_PATH`. |
| `401 NOT_AUTHORIZED` | Wrong Key ID or Issuer ID, a revoked key, or a `.p8` that doesn’t match the Key ID. Also check your Mac’s clock. |
| `403 FORBIDDEN` | The key’s role can’t access that resource. |
| `404 NOT_FOUND` | Wrong `app_id`. Get it from `list_apps`. |
