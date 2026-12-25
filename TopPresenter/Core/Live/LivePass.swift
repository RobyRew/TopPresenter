//
//  LivePass.swift
//  TopPresenter
//
//  Signing in at a platform: the operator types a short code on the platform's
//  own page, and this app never sees a password. What it gets instead lasts a
//  few hours and is exchanged for a new one without anybody noticing.
//

import Foundation

/// Asks the internet. Another one stands in for it in tests.
typealias LiveLoad = @Sendable (URLRequest) async throws -> (Data, Int)

nonisolated enum LiveNet {
    @Sendable static func load(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, answer) = try await URLSession.shared.data(for: request)
        return (data, (answer as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func form(_ link: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: link)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var plain = CharacterSet(charactersIn: "a"..."z")
        plain.formUnion(CharacterSet(charactersIn: "A"..."Z"))
        plain.formUnion(CharacterSet(charactersIn: "0123456789-._~"))
        request.httpBody = Data(fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }.joined(separator: "&").utf8)
        return request
    }

    static func request(_ method: String, _ link: String, _ query: [(String, String)], body: [String: Any]? = nil) throws -> URLRequest {
        var parts = URLComponents(string: link)!
        if !query.isEmpty { parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        // A plus sign in a value would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!, timeoutInterval: 15)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        }
        return request
    }
}

/// What a platform gives after the sign-in. Kept in the keychain.
nonisolated struct LivePass: Codable, Equatable, Sendable {
    var client: String
    /// Only Google and Kick have one for their apps.
    var secret = ""
    var access: String
    var refresh = ""
    var login = ""
    var user = ""
    /// What the operator has allowed.
    var scopes: [String] = []
}

nonisolated struct LiveSignIn: Sendable {
    enum Service: Sendable { case twitch, google }
    let service: Service
    let client: String
    var secret = ""
    var load: LiveLoad = LiveNet.load

    struct Code: Equatable, Sendable {
        var device: String
        /// What the operator types.
        var user: String
        var page: String
        var interval: Double
        var end: Date
    }

    /// All that the app can do there; it is asked for once.
    var scopes: [String] {
        switch service {
        case .twitch: ["user:read:chat", "user:write:chat", "channel:manage:polls", "channel:manage:broadcast", "moderator:manage:chat_messages", "moderator:manage:banned_users"]
        case .google: ["https://www.googleapis.com/auth/youtube"]
        }
    }
    private var links: (code: String, token: String) {
        switch service {
        case .twitch: ("https://id.twitch.tv/oauth2/device", "https://id.twitch.tv/oauth2/token")
        case .google: ("https://oauth2.googleapis.com/device/code", "https://oauth2.googleapis.com/token")
        }
    }
    private var asksAnew: ChatFault {
        ChatFault(text: service == .twitch ? String(localized: "Twitch asks for a new sign-in.", comment: "Error — chat of a stream") : String(localized: "YouTube asks for a new sign-in.", comment: "Error — chat of a stream"))
    }

    private struct Fault: Decodable { var message: String?, error: String?, error_description: String? }
    /// The name of the fault for the app, and the words for the operator.
    private func fault(_ data: Data, _ status: Int) -> (name: String, words: String) {
        let said = try? JSONDecoder().decode(Fault.self, from: data)
        let name = service == .twitch ? said?.message : said?.error
        return (name ?? "", said?.error_description ?? said?.message ?? said?.error ?? "\(service == .twitch ? "Twitch" : "YouTube"): \(status)")
    }

    /// A code for the page of the platform.
    func begin() async throws -> Code {
        struct Answer: Decodable { var device_code: String, user_code: String, verification_uri: String?, verification_url: String?, interval: Double?, expires_in: Double }
        let (data, status) = try await load(LiveNet.form(links.code, ["client_id": client, service == .twitch ? "scopes" : "scope": scopes.joined(separator: " ")]))
        guard status == 200 else { throw ChatFault(text: fault(data, status).words) }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return Code(device: answer.device_code, user: answer.user_code, page: answer.verification_uri ?? answer.verification_url ?? "", interval: max(answer.interval ?? 5, 1), end: .now + answer.expires_in)
    }

    /// Asks until the operator has typed it.
    @concurrent
    func wait(for code: Code) async throws -> LivePass {
        var pause = code.interval
        while Date.now < code.end {
            try await Task.sleep(for: .seconds(pause))
            var fields = ["client_id": client, "device_code": code.device, "grant_type": "urn:ietf:params:oauth:grant-type:device_code"]
            if service == .twitch { fields["scopes"] = scopes.joined(separator: " ") } else { fields["client_secret"] = secret }
            let (data, status) = try await load(LiveNet.form(links.token, fields))
            if status == 200 { return try await owner(of: data, before: nil) }
            let said = fault(data, status)
            switch said.name {
            case "authorization_pending": continue
            // Asked too often: from now on more slowly.
            case "slow_down": pause += 5
            default: throw ChatFault(text: said.words)
            }
        }
        throw ChatFault(text: String(localized: "The code has expired. Ask for a new one.", comment: "Error — sign-in"))
    }

    /// Twitch's for a new pass can be used once: the answer has to be kept at
    /// once.
    func renew(_ pass: LivePass) async throws -> LivePass {
        var fields = ["client_id": pass.client, "grant_type": "refresh_token", "refresh_token": pass.refresh]
        if !pass.secret.isEmpty { fields["client_secret"] = pass.secret }
        let (data, status) = try await load(LiveNet.form(links.token, fields))
        // Not there for the moment is no reason to sign in again.
        guard status < 500, status != 429, status != 0 else { throw URLError(.badServerResponse) }
        guard status == 200 else { throw asksAnew }
        return try await owner(of: data, before: pass)
    }

    private func owner(of data: Data, before: LivePass?) async throws -> LivePass {
        struct Tokens: Decodable { var access_token: String, refresh_token: String? }
        let tokens = try JSONDecoder().decode(Tokens.self, from: data)
        var pass = before ?? LivePass(client: client, secret: secret, access: "")
        pass.access = tokens.access_token
        // Google gives it only with the sign-in, Twitch a new one each time.
        if let new = tokens.refresh_token { pass.refresh = new }
        guard before == nil || pass.user.isEmpty else { return pass }
        switch service {
        case .twitch:
            struct Owner: Decodable { var login: String, user_id: String, scopes: [String]? }
            var request = URLRequest(url: URL(string: "https://id.twitch.tv/oauth2/validate")!, timeoutInterval: 20)
            request.setValue("OAuth " + pass.access, forHTTPHeaderField: "Authorization")
            let (data, status) = try await load(request)
            guard status == 200 else { throw ChatFault(text: fault(data, status).words) }
            let owner = try JSONDecoder().decode(Owner.self, from: data)
            (pass.login, pass.user, pass.scopes) = (owner.login, owner.user_id, owner.scopes ?? [])
        case .google:
            struct Channels: Decodable {
                struct Item: Decodable { struct Snippet: Decodable { var title: String }; var id: String, snippet: Snippet }
                var items: [Item]?
            }
            var request = try LiveNet.request("GET", YouTubeLive.address + "channels", [("mine", "true"), ("part", "snippet")])
            request.setValue("Bearer " + pass.access, forHTTPHeaderField: "Authorization")
            let (data, status) = try await load(request)
            guard status == 200 else { throw ChatFault(text: YouTubeLive.words(data, status).text) }
            guard let channel = try JSONDecoder().decode(Channels.self, from: data).items?.first else {
                throw ChatFault(text: String(localized: "This Google account has no channel on YouTube.", comment: "Error — sign-in"))
            }
            (pass.login, pass.user, pass.scopes) = (channel.snippet.title, channel.id, scopes)
        }
        return pass
    }
}

/// Holds a pass for everybody who needs it. Several notice at the same moment
/// that it is too old, and only one of them may ask for a new one: with Twitch
/// the second would use up what the first has just got.
actor PassKeeper {
    private var pass: LivePass
    private var renewing: Task<LivePass, any Error>?
    private let renew: @Sendable (LivePass) async throws -> LivePass
    private let kept: @Sendable (LivePass) async -> Void

    init(_ pass: LivePass, renew: @escaping @Sendable (LivePass) async throws -> LivePass, kept: @escaping @Sendable (LivePass) async -> Void) {
        (self.pass, self.renew, self.kept) = (pass, renew, kept)
    }

    func now() -> LivePass { pass }

    /// One that is newer than `old`.
    func after(_ old: LivePass) async throws -> LivePass {
        if pass.access != old.access { return pass }
        if let renewing { return try await renewing.value }
        let task = Task { [pass, renew] in try await renew(pass) }
        renewing = task
        defer { renewing = nil }
        let new = try await task.value
        pass = new
        await kept(new)
        return new
    }

    /// Asks with the pass, and once more with a new one.
    func ask(_ request: URLRequest, _ load: LiveLoad, sign: @Sendable (inout URLRequest, LivePass) -> Void) async throws -> (Data, Int) {
        var request = request
        let used = pass
        sign(&request, used)
        let answer = try await load(request)
        guard answer.1 == 401 else { return answer }
        try await sign(&request, after(used))
        return try await load(request)
    }
}
