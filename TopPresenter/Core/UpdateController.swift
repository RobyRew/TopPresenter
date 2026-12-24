//
//  UpdateController.swift
//  TopPresenter
//
//  Thin wrapper around Sparkle's updater so the rest of the app (menu command,
//  Settings ▸ Updates, the in-app Versions picker) can drive it with plain Swift.
//  Sparkle handles the launch + scheduled checks, the quiet "update available" UI,
//  EdDSA signature verification, download → install → relaunch, opt-out, and the
//  optional silent auto-download. See UPDATES.md for the (per-app, one-time) setup.
//

import Foundation
import Combine
import Sparkle

/// Which releases the updater is allowed to offer.
///
/// Stored, not held in memory: the beta opt-in used to live in a plain `var` on
/// the Sparkle delegate, so every launch came back on the stable channel. Every
/// item the feed had ever published was on the beta channel, so the app checked,
/// found nothing it was allowed to see, and reported "up to date" — with a
/// newer build sitting in the feed the whole time.
enum UpdateChannel: String, CaseIterable, Identifiable, Sendable {
    case stable, beta
    var id: String { rawValue }

    static let defaultsKey = "updateChannel"

    var localizedName: String {
        switch self {
        case .stable: return String(localized: "Stabil", comment: "Update channel")
        case .beta:   return String(localized: "Beta", comment: "Update channel")
        }
    }

    /// The Sparkle channels this choice may draw from. Stable items carry no
    /// channel at all, which is why the stable set is empty rather than
    /// `["stable"]`; beta sees both.
    var sparkleChannels: Set<String> {
        switch self {
        case .stable: return []
        case .beta:   return ["beta"]
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> UpdateChannel {
        defaults.string(forKey: defaultsKey).flatMap(UpdateChannel.init(rawValue:)) ?? .stable
    }
}

@MainActor
final class UpdateController: ObservableObject {
    /// Mirrors the updater so the "Check for Updates…" menu item enables/disables.
    @Published var canCheckForUpdates = false

    private let controller: SPUStandardUpdaterController
    private let delegate = UpdaterDelegate()
    private var observers: Set<AnyCancellable> = []

    var updater: SPUUpdater { controller.updater }

    init() {
        controller = SPUStandardUpdaterController(startingUpdater: false,
                                                  updaterDelegate: delegate,
                                                  userDriverDelegate: nil)
        // Start Sparkle only when a real EdDSA key is configured (a placeholder
        // SUPublicEDKey makes startUpdater abort) and never inside the test host.
        guard Self.updatesConfigured, !Self.isRunningTests else { return }
        controller.startUpdater()
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheckForUpdates)
        // Whoever changes them, the settings page or Sparkle in a window of its
        // own: the rows that depend on them stayed as they were.
        let updater = controller.updater
        updater.publisher(for: \.automaticallyChecksForUpdates).map { _ in }
            .merge(with: updater.publisher(for: \.automaticallyDownloadsUpdates).map { _ in },
                   updater.publisher(for: \.updateCheckInterval).map { _ in })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &observers)
    }

    /// True once `SUPublicEDKey` holds a real key (see UPDATES.md), not the placeholder.
    static var updatesConfigured: Bool {
        let key = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !key.isEmpty && !key.hasPrefix("REPLACE_WITH")
    }

    private static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func checkForUpdates() { controller.updater.checkForUpdates() }

    // MARK: Settings-bound conveniences

    var automaticallyChecksForUpdates: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }
    var automaticallyDownloadsUpdates: Bool {
        get { updater.automaticallyDownloadsUpdates }
        set { updater.automaticallyDownloadsUpdates = newValue }
    }
    /// Seconds between scheduled checks while running (Info.plist seeds the default).
    var updateCheckInterval: TimeInterval {
        get { updater.updateCheckInterval }
        set { updater.updateCheckInterval = newValue }
    }
    var lastUpdateCheckDate: Date? { updater.lastUpdateCheckDate }

    /// The channel the operator chose. Persisted; the delegate reads it on
    /// every check, so a change takes effect at the next check without a
    /// restart.
    var channel: UpdateChannel {
        get { delegate.channel }
        set {
            guard newValue != delegate.channel else { return }
            delegate.channel = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: UpdateChannel.defaultsKey)
            objectWillChange.send()
        }
    }

    /// Install a SPECIFIC appcast item (the same build again, or a newer one
    /// from any channel): Sparkle is made to pick that item, verifies its EdDSA
    /// signature, installs and relaunches. The delegate resets itself when the
    /// check cycle finishes.
    ///
    /// `channel` is the item's own channel: a beta row asked for on the stable
    /// channel was filtered out by `allowedChannels` before the comparator ever
    /// saw it, so the check ended in "up to date".
    ///
    /// Not for an OLDER build: Sparkle's installer refuses to replace an app
    /// with a lower CFBundleVersion ("updates that downgrade … are not
    /// allowed"), after the download. `VersionsView` sends those to the
    /// release page instead.
    func install(versionString: String, channel: String = "") {
        delegate.setTarget(version: versionString, channel: channel)
        controller.updater.checkForUpdates()
    }

    /// How an appcast build number stands against the running one.
    static func compareToRunning(build: String) -> ComparisonResult {
        let running = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        guard !running.isEmpty, !build.isEmpty else { return .orderedSame }
        return SUStandardVersionComparator.default.compareVersion(running, toVersion: build)
    }
}

// MARK: - Sparkle delegate (channels + targeted-version install)

private final class UpdaterDelegate: NSObject, SPUUpdaterDelegate {
    // Written from the main actor (UpdateController), read from whatever queue
    // Sparkle runs its update cycle on. ObjC delegate protocols slip past Swift 6's
    // isolation checking, so guard the state explicitly — otherwise a check can
    // read a half-written channel/target and pick the wrong appcast item.
    private let lock = NSLock()
    /// Seeded from UserDefaults so the choice survives a relaunch.
    private var _channel: UpdateChannel = UpdateChannel.load()
    private var _targetVersion: String?
    private var _targetChannel: String?

    var channel: UpdateChannel {
        get { lock.withLock { _channel } }
        set { lock.withLock { _channel = newValue } }
    }
    var targetVersion: String? { lock.withLock { _targetVersion } }

    func setTarget(version: String?, channel: String?) {
        lock.withLock {
            _targetVersion = version
            _targetChannel = (channel?.isEmpty ?? true) ? nil : channel
        }
    }

    /// The chosen channel, plus the channel of an item asked for by version.
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        lock.withLock {
            var channels = _channel.sparkleChannels
            if let extra = _targetChannel { channels.insert(extra) }
            return channels
        }
    }

    func versionComparator(for updater: SPUUpdater) -> (any SUVersionComparison)? {
        guard let target = targetVersion else { return nil }
        return TargetVersionComparator(target: target)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        setTarget(version: nil, channel: nil)
    }
}

/// A comparator that ranks one specific version as the newest, so Sparkle selects
/// (and installs) exactly that appcast item — used for an explicit install or reinstall.
private final class TargetVersionComparator: NSObject, SUVersionComparison {
    let target: String
    private let standard = SUStandardVersionComparator()
    init(target: String) { self.target = target }

    /// Sparkle asks `compare(host, item) == .orderedAscending` to decide whether
    /// an item is an update. The target against itself answers ascending, so the
    /// running build's own item counts as one (a reinstall); it used to fall
    /// through to the standard comparison, which said "same" and ended the
    /// check with "up to date".
    func compareVersion(_ versionA: String, toVersion versionB: String) -> ComparisonResult {
        if versionA == target && versionB == target { return .orderedAscending }
        if versionA == target && versionB != target { return .orderedDescending }
        if versionB == target && versionA != target { return .orderedAscending }
        return standard.compareVersion(versionA, toVersion: versionB)
    }
}
