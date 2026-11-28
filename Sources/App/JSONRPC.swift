import Foundation

struct RPCRequest: Decodable {
    let jsonrpc: String
    let id: JSONValue?          // string or number; absent for notifications
    let method: String
    let params: JSONValue?
}

struct RPCError: Error, Encodable {
    let code: Int
    let message: String
    static func methodNotFound(_ m: String) -> RPCError { .init(code: -32601, message: "Method not found: \(m)") }
    static func invalidParams(_ m: String) -> RPCError { .init(code: -32602, message: m) }
    static let parseError = RPCError(code: -32700, message: "Parse error")
}

struct RPCResponse: Encodable {
    let jsonrpc = "2.0"
    let id: JSONValue
    var result: JSONValue?
    var error: RPCError?
}
