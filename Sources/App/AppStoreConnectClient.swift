import Foundation
import AsyncHTTPClient
import Crypto

/// Minimal App Store Connect API client.
/// Auth: ES256-signed JWT from an API key (App Store Connect → Users and Access → Integrations).
actor AppStoreConnectClient {
    struct Config {
        let keyID: String
        let issuerID: String
        let privateKeyPEM: String

        /// Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_PRIVATE_KEY_PATH (or ASC_PRIVATE_KEY with the PEM contents).
        static func fromEnvironment() throws -> Config {
            let env = ProcessInfo.processInfo.environment
            guard let keyID = env["ASC_KEY_ID"], let issuerID = env["ASC_ISSUER_ID"] else {
                throw ASCError.missingConfig("Set ASC_KEY_ID and ASC_ISSUER_ID")
            }
            let pem: String
            if let inline = env["ASC_PRIVATE_KEY"] {
                pem = inline
            } else if let path = env["ASC_PRIVATE_KEY_PATH"] {
                pem = try String(contentsOfFile: (path as NSString).expandingTildeInPath, encoding: .utf8)
            } else {
                throw ASCError.missingConfig("Set ASC_PRIVATE_KEY_PATH to your AuthKey_XXXX.p8 file")
            }
            return Config(keyID: keyID, issuerID: issuerID, privateKeyPEM: pem)
        }
    }

    enum ASCError: Error, CustomStringConvertible {
        case missingConfig(String)
        case http(Int, String)
        var description: String {
            switch self {
            case .missingConfig(let m): return "App Store Connect not configured: \(m)"
            case .http(let code, let body): return "App Store Connect API error \(code): \(body)"
            }
        }
    }

    private let config: Config
    private let key: P256.Signing.PrivateKey
    private var cachedToken: (value: String, expires: Date)?
    private let baseURL = URL(string: "https://api.appstoreconnect.apple.com")!

    init(config: Config) throws {
        self.config = config
        self.key = try P256.Signing.PrivateKey(pemRepresentation: config.privateKeyPEM)
    }

    /// Returns a cached JWT, regenerating it shortly before expiry (Apple allows max 20 min).
    func token() throws -> String {
        if let t = cachedToken, t.expires.timeIntervalSinceNow > 60 { return t.value }
        let now = Date()
        let exp = now.addingTimeInterval(15 * 60)
        let header = ["alg": "ES256", "kid": config.keyID, "typ": "JWT"]
        let payload: [String: Any] = [
            "iss": config.issuerID,
            "iat": Int(now.timeIntervalSince1970),
            "exp": Int(exp.timeIntervalSince1970),
            "aud": "appstoreconnect-v1",
        ]
        let signingInput = try b64url(JSONSerialization.data(withJSONObject: header)) + "."
                         + b64url(JSONSerialization.data(withJSONObject: payload))
        let sig = try key.signature(for: Data(signingInput.utf8))
        let jwt = signingInput + "." + b64url(sig.rawRepresentation)
        cachedToken = (jwt, exp)
        return jwt
    }

    /// GET a JSON:API resource, e.g. "/v1/apps", with query parameters.
    func get(_ path: String, query: [String: String] = [:]) async throws -> JSONValue {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        // AsyncHTTPClient (SwiftNIO) behaves the same on macOS and Linux;
        // Linux URLSession (libcurl) can hang against Apple's API.
        var req = HTTPClientRequest(url: comps.url!.absoluteString)
        req.headers.add(name: "Authorization", value: "Bearer \(try token())")
        req.headers.add(name: "Accept", value: "application/json")
        let res = try await HTTPClient.shared.execute(req, timeout: .seconds(30))
        let body = try await res.body.collect(upTo: 10 * 1024 * 1024)
        let data = Data(body.readableBytesView)
        let status = Int(res.status.code)
        guard (200..<300).contains(status) else {
            throw ASCError.http(status, String(decoding: data.prefix(2000), as: UTF8.self))
        }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    private nonisolated func b64url(_ d: Data) -> String {
        d.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
