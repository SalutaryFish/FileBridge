import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct TokenSet: Codable, Hashable, Sendable {
    var clientID: String
    var access: String
    var refresh: String?
    var idToken: String?
    var expires: Date
    var scopes: [String]
    var email: String?
    var subject: String
    var canUsePlan: Bool { scopes.contains(ChatGPTSignIn.planScope) }
}

struct SignInError: Error, Hashable, Sendable { var message: String; var mustSignInAgain = false }

/// Sign in with ChatGPT, the open-source app flow: OAuth with PKCE and a callback on 127.0.0.1.
/// The first sign-in also registers this copy of the app and returns its own client ID.
struct ChatGPTSignIn: Sendable {
    static let planScope = "chatgpt.tokens.use.direct"
    static let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    static let issuer = "https://auth.openai.com"
    static let tokenURL = "https://auth.openai.com/api/accounts/oauth/token"
    static let keysURL = "https://auth.openai.com/.well-known/jwks.json"
    static let resource = "https://api.openai.com/v1"
    static let callbackPath = "/auth/callback"

    let appName: String
    /// A random ID made once per install and kept.
    let hostID: String
    /// From an earlier sign-in, if there was one.
    let clientID: String?
    let redirect: String
    let state = Hash.base64url(Hash.randomBytes(32))
    let nonce = Hash.base64url(Hash.randomBytes(32))
    let verifier = Hash.base64url(Hash.randomBytes(48))

    init(appName: String, hostID: String, clientID: String?, port: UInt16) {
        self.appName = appName
        self.hostID = hostID
        self.clientID = clientID
        redirect = "http://127.0.0.1:\(port)\(Self.callbackPath)"
    }

    static func form(_ fields: [(String, String)]) -> String {
        var ok = CharacterSet.alphanumerics
        ok.insert(charactersIn: "-._~")
        ok.formIntersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        return fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: ok)!)" }.joined(separator: "&")
    }

    var authorizeURL: URL {
        var q = [("response_type", "code"), ("client_id", clientID ?? "dynamic_agent_client"), ("redirect_uri", redirect),
                 ("scope", Self.scopes), ("resource", Self.resource), ("state", state), ("nonce", nonce),
                 ("code_challenge_method", "S256"), ("code_challenge", Hash.base64url(Hash.sha256(Data(verifier.utf8))))]
        if clientID == nil { q += [("agent_name_hint", appName), ("ext_agent_host_id", hostID)] }
        return URL(string: "\(Self.issuer)/api/accounts/authorize?" + Self.form(q))!
    }

    /// Reads the browser's request to the callback. Nil means it was for something else, like an icon.
    func callback(_ requestLine: String) throws -> (code: String, clientID: String)? {
        let bits = requestLine.split(separator: " ")
        guard bits.count >= 2, bits[0] == "GET", let u = URLComponents(string: "http://127.0.0.1" + bits[1]), u.path == Self.callbackPath else { return nil }
        let q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard q["state"] == state else { return nil }
        if let e = q["error"] {
            throw SignInError(message: e == "access_denied" ? "Sign-in was cancelled." : "ChatGPT could not sign you in (\(e)).")
        }
        guard let code = q["code"], !code.isEmpty else { throw SignInError(message: "ChatGPT did not finish signing you in.") }
        if let mine = clientID {
            if let sent = q["client_id"], sent != mine { throw SignInError(message: "The sign-in reply was for a different app.") }
            return (code, mine)
        }
        guard let issued = q["client_id"], !issued.isEmpty, issued != "dynamic_agent_client" else {
            throw SignInError(message: "ChatGPT did not register this app. Try again.")
        }
        return (code, issued)
    }

    private static func post(_ fields: [(String, String)]) -> URLRequest {
        var r = URLRequest(url: URL(string: tokenURL)!)
        r.httpMethod = "POST"
        r.timeoutInterval = 30
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(form(fields).utf8)
        return r
    }

    func exchange(code: String, clientID: String, _ t: Transport, verify: @Sendable (JWT) async throws -> Void) async throws -> TokenSet {
        let r = try await t.data(Self.post([("grant_type", "authorization_code"), ("client_id", clientID), ("code", code),
                                            ("code_verifier", verifier), ("redirect_uri", redirect), ("resource", Self.resource)]))
        guard r.status == 200, let j = JSONValue.parse(r.data), let access = j["access_token"]?.stringValue,
              let raw = j["id_token"]?.stringValue, let jwt = JWT(raw) else {
            throw SignInError(message: "ChatGPT did not accept the sign-in. Try again.")
        }
        try await verify(jwt)
        let sub = try jwt.check(issuer: Self.issuer, audience: clientID, nonce: nonce)
        return TokenSet(clientID: clientID, access: access, refresh: j["refresh_token"]?.stringValue, idToken: raw,
                        expires: Date().addingTimeInterval(Double(j["expires_in"]?.intValue ?? 3600)),
                        scopes: (j["scope"]?.stringValue ?? "").split(separator: " ").map(String.init),
                        email: jwt.claims["email"]?.stringValue, subject: sub)
    }

    static func refresh(_ old: TokenSet, _ t: Transport) async throws -> TokenSet {
        guard let refresh = old.refresh else { throw SignInError(message: "Sign in to ChatGPT again.", mustSignInAgain: true) }
        let r = try await t.data(post([("grant_type", "refresh_token"), ("client_id", old.clientID), ("refresh_token", refresh), ("resource", resource)]))
        guard r.status == 200, let j = JSONValue.parse(r.data), let access = j["access_token"]?.stringValue else {
            // Only a clear refusal ends the session. A server hiccup does not.
            let over = (400..<500).contains(r.status) && r.status != 429
            throw SignInError(message: over ? "Your ChatGPT sign-in has ended. Sign in again." : "ChatGPT could not renew your sign-in just now.", mustSignInAgain: over)
        }
        var n = old
        n.access = access
        n.refresh = j["refresh_token"]?.stringValue ?? refresh
        n.idToken = j["id_token"]?.stringValue ?? old.idToken
        n.expires = Date().addingTimeInterval(Double(j["expires_in"]?.intValue ?? 3600))
        if let s = j["scope"]?.stringValue { n.scopes = s.split(separator: " ").map(String.init) }
        return n
    }

    static func revoke(_ t: TokenSet, _ web: Transport) async {
        guard let refresh = t.refresh,
              let c = try? await web.data(Providers.get("\(issuer)/.well-known/openid-configuration", [:])), c.status == 200,
              let end = JSONValue.parse(c.data)?["revocation_endpoint"]?.stringValue, end.hasPrefix(issuer + "/"), let url = URL(string: end) else { return }
        var r = post([("token", refresh), ("token_type_hint", "refresh_token"), ("client_id", t.clientID)])
        r.url = url
        _ = try? await web.data(r)
    }
}

/// An ID token, taken apart. Checking the signature needs Apple's Security framework, so the app does that part.
struct JWT: Sendable {
    var header: JSONValue
    var claims: JSONValue
    var signed: Data
    var signature: Data

    init?(_ raw: String) {
        let p = raw.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 3, let h = Hash.fromBase64url(p[0]).flatMap({ JSONValue.parse($0) }),
              let c = Hash.fromBase64url(p[1]).flatMap({ JSONValue.parse($0) }), let s = Hash.fromBase64url(p[2]) else { return nil }
        (header, claims, signed, signature) = (h, c, Data("\(p[0]).\(p[1])".utf8), s)
    }

    /// Returns the account ID once issuer, audience, expiry and nonce all match.
    func check(issuer: String, audience: String, nonce: String, now: Date = Date()) throws -> String {
        let aud = claims["aud"]?.stringValue.map { [$0] } ?? (claims["aud"]?.arrayValue ?? []).compactMap(\.stringValue)
        guard claims["iss"]?.stringValue == issuer, aud.contains(audience), claims["nonce"]?.stringValue == nonce,
              let exp = claims["exp"]?.intValue, Double(exp) > now.timeIntervalSince1970 - 60,
              let sub = claims["sub"]?.stringValue, !sub.isEmpty else {
            throw SignInError(message: "The reply from ChatGPT did not check out, so it was thrown away.")
        }
        return sub
    }

    /// The RSA public key for this token, in the form Apple's Security framework wants.
    func publicKey(from keys: JSONValue) -> Data? {
        guard header["alg"]?.stringValue == "RS256", let kid = header["kid"]?.stringValue,
              let k = keys["keys"]?.arrayValue?.first(where: { $0["kid"]?.stringValue == kid && $0["kty"]?.stringValue == "RSA" }),
              let n = k["n"]?.stringValue.flatMap(Hash.fromBase64url), let e = k["e"]?.stringValue.flatMap(Hash.fromBase64url) else { return nil }
        func wrap(_ tag: UInt8, _ d: Data) -> Data {
            var len: [UInt8] = []
            if d.count < 128 { len = [UInt8(d.count)] } else {
                var c = d.count
                while c > 0 { len.insert(UInt8(c & 255), at: 0); c >>= 8 }
                len.insert(0x80 | UInt8(len.count), at: 0)
            }
            return Data([tag] + len) + d
        }
        func int(_ d: Data) -> Data {
            var b = Data(d.drop { $0 == 0 })
            if b.first.map({ $0 >= 0x80 }) ?? true { b.insert(0, at: b.startIndex) }
            return wrap(2, b)
        }
        return wrap(0x30, int(n) + int(e))
    }
}
