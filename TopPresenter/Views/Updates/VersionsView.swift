//
//  VersionsView.swift
//  TopPresenter
//
//  The in-app "all versions" list — reads the Sparkle appcast (the same feed Sparkle
//  uses, so version identifiers match exactly) and lets the user install or ROLL BACK
//  to any published release with one click. The install routes through Sparkle
//  (UpdateController.install), which verifies the EdDSA signature, installs, relaunches.
//

import SwiftUI

// MARK: - Appcast model + parser

struct AppcastItem: Identifiable {
    var title = ""
    var version = ""        // sparkle:version — what Sparkle compares + what we install
    var shortVersion = ""   // sparkle:shortVersionString — display
    var notes = ""          // <description> (HTML)
    var channel = ""        // "" = stable
    var pubDate = ""
    var url = ""
    var id: String { version.isEmpty ? shortVersion + url : version }

    /// The feed writes "Sun, 14 Dec 2026 18:02:11 +0000".
    var day: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return format.date(from: pubDate)?.formatted(date: .long, time: .omitted) ?? pubDate
    }

    /// The release's page, from a GitHub download URL
    /// (`…/releases/download/<tag>/<file>` → `…/releases/tag/<tag>`); the
    /// archive itself for any other host.
    var releasePage: URL? {
        guard let download = URL(string: url) else { return nil }
        let parts = download.pathComponents
        if let i = parts.firstIndex(of: "download"), i > 0, parts[i - 1] == "releases", i + 1 < parts.count,
           var page = URLComponents(url: download, resolvingAgainstBaseURL: false) {
            page.path = (parts[..<i] + ["tag", parts[i + 1]]).joined(separator: "/").replacingOccurrences(of: "//", with: "/")
            return page.url
        }
        return download
    }
}

/// Minimal, namespace-agnostic appcast parser (element names arrive qualified, e.g.
/// "sparkle:version", because XMLParser namespace processing is off by default).
final class AppcastParser: NSObject, XMLParserDelegate {
    private var items: [AppcastItem] = []
    private var current: AppcastItem?
    private var text = ""

    func parse(_ data: Data) -> [AppcastItem] {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
        return items
    }

    func parser(_ parser: XMLParser, didStartElement el: String, namespaceURI: String?,
                qualifiedName: String?, attributes attr: [String: String]) {
        text = ""
        if el == "item" {
            current = AppcastItem()
        } else if el == "enclosure" {
            if let u = attr["url"] { current?.url = u }
            if let v = attr["sparkle:version"], !v.isEmpty { current?.version = v }
            if let s = attr["sparkle:shortVersionString"], !s.isEmpty { current?.shortVersion = s }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch el {
        case "title": current?.title = t
        case "sparkle:version": if !t.isEmpty { current?.version = t }
        case "sparkle:shortVersionString": if !t.isEmpty { current?.shortVersion = t }
        case "sparkle:channel": current?.channel = t
        case "pubDate": current?.pubDate = t
        case "description": if !t.isEmpty { current?.notes = t }
        case "item": if let c = current { items.append(c) }; current = nil
        default: break
        }
        text = ""
    }
}

private func stripHTML(_ s: String) -> String {
    s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
     .replacingOccurrences(of: "&nbsp;", with: " ")
     .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
     .trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - View

struct VersionsView: View {
    @EnvironmentObject private var updater: UpdateController
    @Environment(\.dismiss) private var dismiss
    @State private var items: [AppcastItem] = []
    @State private var loading = true
    @State private var error: String?

    private var currentShort: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        SheetFrame(title: String(localized: "Toate versiunile", comment: "Versions title"),
                   text: String(localized: "A newer one is installed here. An older one is downloaded from its page.", comment: "Under the title of the list of versions")) {
            Group {
                if loading {
                    ProgressView()
                } else if let error {
                    EmptyStage(title: String(localized: "Nu s-au putut încărca versiunile", comment: "Error"), text: error, systemImage: "wifi.exclamationmark")
                } else if items.isEmpty {
                    EmptyStage(title: String(localized: "Nicio versiune publicată încă", comment: "Empty"),
                               text: String(localized: "Apare aici după prima lansare cu actualizări.", comment: "Empty detail"), systemImage: "shippingbox")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { item in
                                row(item)
                                if item.id != items.last?.id { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 24) }
                            }
                        }
                    }
                }
            }
        } buttons: {
            Button(String(localized: "Close", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
        }
        .task { await load() }
    }

    private func row(_ item: AppcastItem) -> some View {
        let order = UpdateController.compareToRunning(build: item.version)
        let isCurrent = !currentShort.isEmpty && item.shortVersion == currentShort && order == .orderedSame
        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(item.shortVersion.isEmpty ? item.version : item.shortVersion).font(.system(size: 14, weight: .semibold))
                    if isCurrent {
                        Text(String(localized: "Installed", comment: "Of the version that is running")).font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 7).frame(height: 18).background(.primary.opacity(0.1), in: .capsule)
                    }
                    Text([item.channel, item.day].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                if !item.notes.isEmpty {
                    Text(stripHTML(item.notes)).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
            switch order {
            case .orderedDescending:
                // Older than the running build: the updater would download it
                // and then refuse to install it.
                Button(String(localized: "Download…", comment: "Versions list: open the release page of an older version")) {
                    if let page = item.releasePage { NSWorkspace.shared.open(page) }
                }
                .buttonStyle(.quiet)
                .disabled(item.releasePage == nil)
                .help(String(localized: "Opens the release page. The updater does not install an older version over a newer one.", comment: "Versions list: tooltip of Download…"))
            case .orderedSame: install(item, String(localized: "Reinstalează", comment: "Reinstall")).buttonStyle(.quiet)
            case .orderedAscending: install(item, String(localized: "Instalează", comment: "Install")).buttonStyle(.smallTile)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
    }

    private func install(_ item: AppcastItem, _ title: String) -> some View {
        Button(title) {
            updater.install(versionString: item.version, channel: item.channel)
            dismiss()
        }
        .disabled(item.version.isEmpty)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed) else {
            error = String(localized: "Feed-ul de actualizări lipsește.", comment: "Missing feed")
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            items = AppcastParser().parse(data)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
