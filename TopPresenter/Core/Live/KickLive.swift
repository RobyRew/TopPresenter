//
//  KickLive.swift
//  TopPresenter
//
//  How many watch on Kick. Its chat is only sent to a server of one's own.
//

import Foundation

nonisolated struct KickLive: Sendable {
    let channel: String
    let client: String
    let secret: String
    var load: LiveLoad = LiveNet.load

    /// Out of a link as the browser has it, or the name by itself.
    static func channel(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func isName(_ part: String) -> Bool { (3...25).contains(part.count) && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") } }
        if isName(text) { return text.lowercased() }
        guard let link = URLComponents(string: text.contains("://") ? text : "https://" + text), let host = link.host?.lowercased(), host == "kick.com" || host.hasSuffix(".kick.com") else { return nil }
        return link.path.split(separator: "/").first.map(String.init).flatMap { isName($0) ? $0.lowercased() : nil }
    }

    private struct Fault: Decodable { var message: String?, error_description: String?, error: String? }
    private func fault(_ data: Data, _ status: Int) -> any Error {
        guard status < 500, status != 0 else { return URLError(.badServerResponse) }
        let said = try? JSONDecoder().decode(Fault.self, from: data)
        return ChatFault(text: said?.error_description ?? said?.message ?? said?.error ?? "Kick: \(status)")
    }

    /// For the app itself, not for a person.
    func pass() async throws -> String {
        struct Answer: Decodable { var access_token: String }
        let (data, status) = try await load(LiveNet.form("https://id.kick.com/oauth/token", ["grant_type": "client_credentials", "client_id": client, "client_secret": secret]))
        guard status == 200 else { throw fault(data, status) }
        return try JSONDecoder().decode(Answer.self, from: data).access_token
    }

    /// nil: the pass is too old.
    func numbers(_ pass: String) async throws -> LiveNumbers? {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Stream: Decodable { var viewer_count: Int?, is_live: Bool? }
                struct Category: Decodable { var name: String? }
                var stream: Stream?, stream_title: String?, category: Category?
            }
            var data: [Item]
        }
        var request = try LiveNet.request("GET", "https://api.kick.com/public/v1/channels", [("slug", channel)])
        request.setValue("Bearer " + pass, forHTTPHeaderField: "Authorization")
        let (data, status) = try await load(request)
        if status == 401 { return nil }
        guard status == 200 else { throw fault(data, status) }
        guard let found = try JSONDecoder().decode(Answer.self, from: data).data.first else {
            throw ChatFault(text: String(localized: "Kick does not know this channel.", comment: "Error — viewers of a stream"))
        }
        return LiveNumbers(viewers: found.stream?.is_live == true ? found.stream?.viewer_count : nil, title: found.stream_title, category: found.category?.name)
    }
}
