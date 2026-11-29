import Foundation

/// A single MCP tool: metadata plus a handler.
struct MCPTool: Sendable {
    let name: String
    let description: String
    let inputSchema: JSONValue
    let handler: @Sendable (JSONValue) async throws -> String

    var listing: JSONValue {
        ["name": .string(name), "description": .string(description), "inputSchema": inputSchema]
    }
}

// MARK: - Helpers

/// Loaded once at startup; tools report the config error if credentials are missing.
let ascClient: Result<AppStoreConnectClient, Error> = Result {
    try AppStoreConnectClient(config: .fromEnvironment())
}

private func client() throws -> AppStoreConnectClient { try ascClient.get() }

private func requireString(_ args: JSONValue, _ key: String) throws -> String {
    guard let v = args[key]?.string, !v.isEmpty else { throw RPCError.invalidParams("'\(key)' is required") }
    return v
}

/// Converts a JSON number to Int without trapping on NaN, infinity or huge values.
private func safeInt(_ d: Double?, clampedTo range: ClosedRange<Int>) -> Int? {
    guard let d, d.isFinite else { return nil }
    let clamped = min(max(d.rounded(.towardZero), Double(range.lowerBound)), Double(range.upperBound))
    return Int(clamped)
}

private func limit(_ args: JSONValue, default d: Int = 25) -> String {
    String(safeInt(args["limit"]?.double, clampedTo: 1...200) ?? d)
}

/// Flattens a JSON:API response into [{id, type, ...attributes}] and pretty-prints it.
private func summarize(_ response: JSONValue) -> String {
    func flatten(_ item: JSONValue) -> JSONValue {
        guard case .object(var out)? = item["attributes"] ?? .object([:]) else { return item }
        out["id"] = item["id"]; out["type"] = item["type"]
        return .object(out)
    }
    var result: [String: JSONValue] = [:]
    switch response["data"] {
    case .array(let items)?: result["data"] = .array(items.map(flatten))
    case let item?: result["data"] = flatten(item)
    case nil: result["data"] = .null
    }
    if let next = response["links"]?["next"] { result["nextPage"] = next }
    if let total = response["meta"]?["paging"]?["total"] { result["total"] = total }
    let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    return String(decoding: (try? enc.encode(JSONValue.object(result))) ?? Data(), as: UTF8.self)
}

private let appIDSchema: JSONValue = ["type": "string", "description": "App Store Connect app ID (from list_apps)"]
private let limitSchema: JSONValue = ["type": "integer", "description": "Max results (1-200, default 25)"]

// MARK: - Tools

enum ToolRegistry {
    static let all: [MCPTool] = [
        MCPTool(
            name: "list_apps",
            description: "List apps in the App Store Connect account (name, bundle ID, SKU).",
            inputSchema: ["type": "object", "properties": ["limit": limitSchema]],
            handler: { args in
                summarize(try await client().get("/v1/apps", query: [
                    "limit": limit(args),
                    "fields[apps]": "name,bundleId,sku,primaryLocale",
                ]))
            }
        ),
        MCPTool(
            name: "list_builds",
            description: "List recent builds for an app, newest first, with processing state and expiry.",
            inputSchema: ["type": "object", "properties": ["app_id": appIDSchema, "limit": limitSchema], "required": ["app_id"]],
            handler: { args in
                summarize(try await client().get("/v1/builds", query: [
                    "filter[app]": try requireString(args, "app_id"),
                    "sort": "-uploadedDate",
                    "limit": limit(args, default: 10),
                    "fields[builds]": "version,uploadedDate,processingState,expired,expirationDate,minOsVersion",
                ]))
            }
        ),
        MCPTool(
            name: "list_app_store_versions",
            description: "List App Store versions for an app with their release/review state.",
            inputSchema: ["type": "object", "properties": ["app_id": appIDSchema, "limit": limitSchema], "required": ["app_id"]],
            handler: { args in
                let id = try requireString(args, "app_id")
                return summarize(try await client().get("/v1/apps/\(id)/appStoreVersions", query: [
                    "limit": limit(args, default: 10),
                    "fields[appStoreVersions]": "versionString,platform,appStoreState,releaseType,createdDate",
                ]))
            }
        ),
        MCPTool(
            name: "list_customer_reviews",
            description: "List recent App Store customer reviews for an app, newest first.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "app_id": appIDSchema,
                    "limit": limitSchema,
                    "rating": ["type": "integer", "description": "Only reviews with this star rating (1-5)"],
                    "territory": ["type": "string", "description": "Three-letter territory code, e.g. USA, IND"],
                ],
                "required": ["app_id"],
            ],
            handler: { args in
                let id = try requireString(args, "app_id")
                var q = ["sort": "-createdDate", "limit": limit(args, default: 20)]
                if let r = safeInt(args["rating"]?.double, clampedTo: 1...5) { q["filter[rating]"] = String(r) }
                if let t = args["territory"]?.string { q["filter[territory]"] = t.uppercased() }
                return summarize(try await client().get("/v1/apps/\(id)/customerReviews", query: q))
            }
        ),
        MCPTool(
            name: "list_beta_groups",
            description: "List TestFlight beta groups for an app.",
            inputSchema: ["type": "object", "properties": ["app_id": appIDSchema, "limit": limitSchema], "required": ["app_id"]],
            handler: { args in
                let id = try requireString(args, "app_id")
                return summarize(try await client().get("/v1/apps/\(id)/betaGroups", query: [
                    "limit": limit(args),
                    "fields[betaGroups]": "name,isInternalGroup,publicLinkEnabled,publicLink,createdDate",
                ]))
            }
        ),
        MCPTool(
            name: "asc_get",
            description: "Read-only GET of any App Store Connect API path (e.g. /v1/apps/123/appInfos). Use for data the other tools don't cover.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "path": ["type": "string", "description": "API path starting with /v1/ or /v2/"],
                    "query": ["type": "object", "description": "Query parameters, e.g. {\"limit\": \"10\"}",
                              "additionalProperties": ["type": "string"]],
                ],
                "required": ["path"],
            ],
            handler: { args in
                let path = try requireString(args, "path")
                guard path.hasPrefix("/v1/") || path.hasPrefix("/v2/"), !path.contains("..") else {
                    throw RPCError.invalidParams("path must start with /v1/ or /v2/")
                }
                var q: [String: String] = [:]
                if case .object(let o)? = args["query"] {
                    for (k, v) in o { q[k] = v.string ?? v.double.flatMap { d in
                            Int(exactly: d).map(String.init) ?? (d.isFinite ? String(d) : nil)
                        } }
                }
                return summarize(try await client().get(path, query: q))
            }
        ),
    ]

    static func find(_ name: String) -> MCPTool? { all.first { $0.name == name } }
}
