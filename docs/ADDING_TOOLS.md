# Adding a tool

Every tool is one entry in `ToolRegistry.all` in `Sources/App/Tools.swift`.

## Example: list in-app purchases

```swift
MCPTool(
    name: "list_in_app_purchases",
    description: "List in-app purchases for an app with their state and type.",
    inputSchema: [
        "type": "object",
        "properties": ["app_id": appIDSchema, "limit": limitSchema],
        "required": ["app_id"],
    ],
    handler: { args in
        let id = try requireString(args, "app_id")
        return summarize(try await client().get("/v1/apps/\(id)/inAppPurchasesV2", query: [
            "limit": limit(args),
            "fields[inAppPurchases]": "name,productId,inAppPurchaseType,state",
        ]))
    }
),
```

## Checklist

1. **Name**: `snake_case`, verb first (`list_*`, `get_*`).
2. **Description**: one plain sentence on what it returns and when to use it. The model reads only this.
3. **Schema**: mark required fields and describe each property.
4. **Keep output small**: always set `fields[...]` and a default `limit`, and wrap the result in `summarize()`.
5. **Errors**: throw `RPCError.invalidParams("…")` for bad input. It reaches the model as readable text.
6. **Read-only**: use `GET` only, unless write access is a deliberate, documented, opt-in feature.

## Test it

```bash
./build.sh && .build/debug/App serve
```

```bash
curl -s -X POST localhost:8080/mcp -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_in_app_purchases","arguments":{"app_id":"123"}}}'
```

Then try it from Claude: *“List the in-app purchases for my app.”*
