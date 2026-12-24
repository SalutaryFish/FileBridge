import AuthenticationServices
import Foundation
import LocalAuthentication
import Network
import Security
import UIKit

// MARK: - Keychain

/// Keys and sign-ins. They never leave this phone or go into backups.
enum Keychain {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "FileBridge", kSecAttrAccount as String: name]
    }
    static func set(_ name: String, _ data: Data) throws {
        SecItemDelete(query(name) as CFDictionary)
        var q = query(name)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else { throw SignInError(message: "The Keychain did not save this (\(s)).") }
    }
    static func get(_ name: String) -> Data? {
        var q = query(name)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    static func remove(_ name: String) { SecItemDelete(query(name) as CFDictionary) }
}

// MARK: - Face ID

final class FaceID: Presence, @unchecked Sendable {
    /// How long one check for approving changes may stand for the next ones. Rules and pairing always ask.
    var minutes: @Sendable () async -> Int = { 0 }
    private let lock = NSLock()
    private var last = Date.distantPast

    func confirmChange(_ reason: String) async -> Bool {
        let wait = Double(await minutes()) * 60, before = lock.withLock { last }
        if wait > 0, Date().timeIntervalSince(before) < wait { return true }
        guard await confirm(reason) else { return false }
        lock.withLock { last = Date() }
        return true
    }
    func confirm(_ reason: String) async -> Bool {
        let c = LAContext()
        // Falls back to the passcode. A phone with neither cannot approve anything.
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

// MARK: - Opening places

struct DeviceOpener: PlaceOpening {
    var basic = BasicOpener()
    func open(_ source: PlaceSource) throws -> OpenRoot {
        guard case .folder(let bookmark) = source else { return try basic.open(source) }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else {
            throw GateError(.notReachable, "iOS no longer allows this folder. Pick it again in Access.")
        }
        return OpenRoot(path: url.path, close: { url.stopAccessingSecurityScopedResource() })
    }
    static func bookmark(_ url: URL) throws -> Data {
        guard url.startAccessingSecurityScopedResource() else { throw GateError(.notReachable, "iOS did not allow this folder.") }
        defer { url.stopAccessingSecurityScopedResource() }
        return try url.bookmarkData()
    }
}

// MARK: - Accounts

/// Holds sign-ins and renews the ChatGPT one when it runs out.
actor Accounts {
    enum Kind: Hashable, Sendable { case key(String), plan(String) }
    private let web: Transport
    private var renewing: Task<TokenSet, Error>?
    init(web: Transport) { self.web = web }

    private func name(_ p: ProviderID) -> String { "key-\(p.rawValue)" }

    func kinds() -> [ProviderID: Kind] {
        var out: [ProviderID: Kind] = [:]
        for p in ProviderID.withAccounts {
            if let d = Keychain.get(name(p)) { out[p] = .key(String(String(decoding: d, as: UTF8.self).suffix(4))) }
        }
        if let t = tokens() { out[.chatgpt] = .plan(t.email ?? "Signed in") }
        return out
    }
    func saveKey(_ p: ProviderID, _ key: String) throws {
        try Keychain.set(name(p), Data(key.utf8))
        if p == .chatgpt { Keychain.remove("chatgpt-tokens") }
    }
    func saveTokens(_ t: TokenSet) throws {
        try Keychain.set("chatgpt-tokens", JSONEncoder().encode(t))
        try Keychain.set("chatgpt-client", Data(t.clientID.utf8))
        Keychain.remove(name(.chatgpt))
    }
    private func tokens() -> TokenSet? { Keychain.get("chatgpt-tokens").flatMap { try? JSONDecoder().decode(TokenSet.self, from: $0) } }
    func savedClient() -> String? { Keychain.get("chatgpt-client").map { String(decoding: $0, as: UTF8.self) } }

    /// One random ID per install, which OpenAI uses to tell copies of the app apart.
    func hostID() throws -> String {
        if let d = Keychain.get("host-id") { return String(decoding: d, as: UTF8.self) }
        let id = UUID().uuidString
        try Keychain.set("host-id", Data(id.utf8))
        return id
    }
    func signOut(_ p: ProviderID) async {
        Keychain.remove(name(p))
        if p == .chatgpt, let t = tokens() {
            Keychain.remove("chatgpt-tokens")
            await ChatGPTSignIn.revoke(t, web)
        }
    }

    func credential(_ p: ProviderID) async throws -> Credential {
        if let d = Keychain.get(name(p)) { return .key(String(decoding: d, as: UTF8.self)) }
        guard p == .chatgpt, let t = tokens() else { throw ProviderError(kind: .signIn, message: "Sign in to \(p.title) first.") }
        if t.expires.timeIntervalSinceNow > 120 { return .plan(t.access) }
        // Refresh tokens work once, so two requests must share one renewal.
        let job = renewing ?? Task { [web] in try await ChatGPTSignIn.refresh(t, web) }
        renewing = job
        do {
            let n = try await job.value
            if renewing == job { renewing = nil; try saveTokens(n) }
            return .plan(n.access)
        } catch let e as SignInError {
            renewing = nil
            if e.mustSignInAgain { Keychain.remove("chatgpt-tokens") }
            throw ProviderError(kind: e.mustSignInAgain ? .signIn : .busy, message: e.message)
        } catch {
            renewing = nil
            throw error
        }
    }
}

// MARK: - Sign in with ChatGPT

/// Waits on 127.0.0.1 for the browser to come back. Nothing outside the phone can reach it.
final class CallbackListener: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "callback")
    let requests: AsyncStream<String>
    private let put: AsyncStream<String>.Continuation

    init() throws {
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: p)
        (requests, put) = AsyncStream<String>.makeStream()
    }
    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] c in self?.take(c) }
        return try await withCheckedThrowingContinuation { k in
            listener.stateUpdateHandler = { [listener] s in
                switch s {
                case .ready: listener.stateUpdateHandler = nil; k.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let e): listener.stateUpdateHandler = nil; k.resume(throwing: e)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
    func stop() { listener.cancel(); put.finish() }

    private func take(_ c: NWConnection) {
        c.start(queue: queue)
        read(c, Data())
    }
    private func read(_ c: NWConnection, _ had: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, done, error in
            guard let self else { return }
            let all = had + (data ?? Data())
            let text = String(decoding: all, as: UTF8.self)
            guard text.contains("\r\n\r\n") else {
                if done || error != nil || all.count > 32_000 { c.cancel() } else { self.read(c, all) }
                return
            }
            let line = text.components(separatedBy: "\r\n")[0]
            let page = "<!doctype html><meta name=viewport content='width=device-width'><body style='font:17px -apple-system;padding:40px 24px'>You can go back to File-Bridge."
            let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n\(page)"
            c.send(content: Data(reply.utf8), completion: .contentProcessed { _ in
                c.cancel()
                self.put.yield(line)
            })
        }
    }
}

@MainActor
final class ChatGPTLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let web: Transport
    private var browser: ASWebAuthenticationSession?
    init(web: Transport) { self.web = web }

    func run(hostID: String, clientID: String?) async throws -> TokenSet {
        let listener = try CallbackListener()
        let port = try await listener.start()
        defer { listener.stop(); browser?.cancel(); browser = nil }
        let flow = ChatGPTSignIn(appName: "File-Bridge", hostID: hostID, clientID: clientID, port: port)

        // The reply comes to the listener, not to a URL scheme. The session only tells us about Cancel.
        let s = ASWebAuthenticationSession(url: flow.authorizeURL, callbackURLScheme: nil) { _, _ in listener.stop() }
        s.presentationContextProvider = self
        browser = s
        guard s.start() else { throw SignInError(message: "The sign-in page did not open.") }

        for await line in listener.requests {
            guard let back = try flow.callback(line) else { continue }
            let web = self.web
            return try await flow.exchange(code: back.code, clientID: back.clientID, web) { jwt in
                let r = try await web.data(Providers.get(ChatGPTSignIn.keysURL, [:]))
                guard r.status == 200, let keys = JSONValue.parse(r.data), let der = jwt.publicKey(from: keys), Self.signed(jwt, der) else {
                    throw SignInError(message: "The reply from ChatGPT was not signed by OpenAI, so it was thrown away.")
                }
            }
        }
        throw SignInError(message: "Sign-in was cancelled.")
    }

    nonisolated private static func signed(_ jwt: JWT, _ der: Data) -> Bool {
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
        guard let key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, nil) else { return false }
        return SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, jwt.signed as CFData, jwt.signature as CFData, nil)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}

// MARK: - Bridge listener

/// Takes connections from computers while File-Bridge is open. Mobile data is never used.
final class BridgeListener: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "bridge")
    private let handle: @Sendable (HTTPRequest) async -> HTTPResponse
    private let ended: @Sendable (String) -> Void
    private let limit: Int

    /// Kept in one place while a request arrives. Passing the parser along by value would copy
    /// everything received so far for each new piece.
    private final class Incoming: @unchecked Sendable {
        var parser = HTTPParser()
        init(limit: Int) { parser.limit = limit }
    }

    /// `local` listens on 127.0.0.1 only, for Linux running inside the app. Nothing else can reach it.
    init(local: Bool = false, handle: @escaping @Sendable (HTTPRequest) async -> HTTPResponse, ended: @escaping @Sendable (String) -> Void) throws {
        let p = NWParameters.tcp
        p.allowLocalEndpointReuse = true
        if local {
            p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Bridge.localPort)!)
            listener = try NWListener(using: p)
        } else {
            p.prohibitedInterfaceTypes = [.cellular]
            listener = try NWListener(using: p, on: NWEndpoint.Port(rawValue: Bridge.port)!)
        }
        self.handle = handle
        self.ended = ended
        limit = local ? HTTPParser.localLimit : HTTPParser().limit
    }
    func start() {
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { c.cancel(); return }
            c.start(queue: self.queue)
            self.read(c, Incoming(limit: self.limit))
        }
        listener.stateUpdateHandler = { [ended] s in
            if case .failed(let e) = s { ended("The bridge stopped: \(e.localizedDescription)") }
        }
        listener.start(queue: queue)
    }
    func stop() { listener.stateUpdateHandler = nil; listener.cancel() }

    private func read(_ c: NWConnection, _ incoming: Incoming) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self else { c.cancel(); return }
            do {
                if let d = data, let request = try incoming.parser.push(d) {
                    Task { self.reply(c, await self.handle(request)) }
                } else if done || error != nil { c.cancel() } else { self.read(c, incoming) }
            } catch { self.reply(c, HTTPResponse(status: (error as? HTTPParser.Bad)?.status ?? 400)) }
        }
    }
    private func reply(_ c: NWConnection, _ r: HTTPResponse) {
        c.send(content: r.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }
}
