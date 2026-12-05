# Auto-updates (Sparkle) — how it works & one-time setup

TopPresenter updates itself with **[Sparkle 2](https://sparkle-project.org)** — the industry
standard for macOS apps distributed outside the App Store. Binaries live on **GitHub Releases**;
a signed **appcast.xml** is published to **GitHub Pages** by CI; the app checks that feed on launch
and on a schedule, verifies each update's **EdDSA signature**, and installs + relaunches. This is the
same setup to reuse for every future macOS app (see *Reuse* below).

## What the user gets (already wired in the app)
- **Automatic checks** on launch + every 2 h (configurable) — Sparkle's scheduler.
- **Quiet prompt** → *Install & Relaunch* (or fully silent if they enable auto-download).
- **Opt out / cadence / beta channel / “Check now”** in **Settings ▸ Actualizări**.
- **Menu**: *TopPresenter ▸ Caută actualizări…* (beside About).
- **All versions**: Settings ▸ Actualizări ▸ **Toate versiunile…** reads the appcast. The running
  version can be reinstalled and a newer one installed from either channel, through Sparkle
  (signature-verified). An OLDER version opens its release page for a manual download: Sparkle's
  installer refuses to replace an app with a lower build number.

## ✅ Status for THIS repo (TopPresenter) — already configured
The one-time setup below is **done**: EdDSA keys generated, `SUPublicEDKey` set in `Info.plist`,
`SPARKLE_PRIVATE_KEY` added as a repo secret, GitHub Pages source = **GitHub Actions** (the appcast is
deployed straight from CI — **there is no `gh-pages` branch**, only `main`), served at
`https://robyrew.github.io/TopPresenter/`. A push to `main` builds and runs the unit tests and
**publishes nothing**. An update reaches the app in two ways: push the `beta` branch (CI tags
`v<version>-beta.N` and adds a feed item on the "beta" channel), or push a `v<version>` tag (the stable
release for that version). Signing is **ad-hoc for now** (see note below — Gatekeeper still says "unidentified
developer" on first open of each version; upgrade to Developer ID later for a clean, silent experience).
The steps below are kept for reference and for reusing this setup in future apps.

## One-time setup (do this once per repo)
1. **Get Sparkle's tools** (matching the framework version, currently 2.9.3):
   `curl -L https://github.com/sparkle-project/Sparkle/releases/download/2.9.3/Sparkle-2.9.3.tar.xz | tar xJ`
   → gives `bin/generate_keys`, `bin/sign_update`, `bin/generate_appcast`.
2. **Generate the signing keys**: `./bin/generate_keys`
   - prints your **public** key → paste it into `Info.plist` under `SUPublicEDKey`
     (replace `REPLACE_WITH_SPARKLE_PUBLIC_ED_KEY`).
   - stores the **private** key in your login Keychain. Export it for CI:
     `./bin/generate_keys -x sparkle_private_key.txt` → copy the file's contents.
3. **Add the repo secret**: GitHub ▸ Settings ▸ Secrets and variables ▸ Actions ▸ New secret
   `SPARKLE_PRIVATE_KEY` = the exported private key. (Never commit it.)
   *Until this secret exists, the CI appcast step no-ops and CI stays green.*
4. **Enable GitHub Pages** with **Source = GitHub Actions** (Settings ▸ Pages). CI builds
   `site/appcast.xml` and deploys it via `actions/deploy-pages` — no `gh-pages` branch, nothing to
   commit into the repo; the feed lives entirely in Pages deployments.
5. **Confirm the feed URL**: `Info.plist ▸ SUFeedURL` = `https://<owner>.github.io/<repo>/appcast.xml`
   (currently `https://robyrew.github.io/TopPresenter/appcast.xml`).

That's it. Every push to the `beta` branch publishes a **beta** appcast item; every `vX.Y.Z` tag
publishes a **stable** one; a push to `main` publishes neither. Versions are compared by a monotonic `CFBundleVersion` (CI sets it to the run number).

## Signing note (current: ad-hoc / "unsigned")
CI ad-hoc-signs the app (`CODE_SIGN_IDENTITY="-"`) so the sandbox + Sparkle installer work with **no
Apple certificates**. Updates install correctly, but macOS Gatekeeper still shows “unidentified
developer” on first open of each version (right-click → Open, or `xattr -cr TopPresenter.app`).

### Later: Developer ID + notarization (silent, Gatekeeper-clean) — drop-in, no app-code change
You already have an Apple team (`FJHAUWNNBH`). The workflow has this mode built in; it turns on
when these six repository secrets exist (all of them — a certificate without its identity
stops the build with an error):
- `MACOS_CERTIFICATE_P12` — the **Developer ID Application** certificate, exported as `.p12`, base64.
- `MACOS_CERTIFICATE_PASSWORD` — the password of that `.p12`.
- `MACOS_SIGNING_IDENTITY` — `Developer ID Application: Name (TEAMID)`.
- `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD` — the Apple ID, the team and an
  **app-specific password** for `notarytool` (not an App Store Connect API key: the workflow
  does not read one).

What CI then does: the build itself stays ad-hoc (`CODE_SIGN_IDENTITY="-"`, so the entitlements
apply); the "Sign uniformly" step re-signs every nested binary and the app with the Developer ID
and the hardened runtime; after packaging, "Notarise and staple" submits the zip and the DMG and
staples the app and the DMG.
- Nothing else changes — the appcast/Sparkle flow is identical.

## Reuse for future macOS apps
Copy, then redo steps 1–5 with that app's own keys/repo:
- App code: `Core/UpdateController.swift`, `Views/Settings/UpdatesSettingsTab.swift`,
  `Views/Updates/VersionsView.swift`, the `UpdaterCommands` in `Core/AppCommands.swift`, and the
  `TopPresenterApp` wiring (`@StateObject` + `.environmentObject` + the command).
- Config: the Sparkle keys in `Info.plist`; the `network.client` + Sparkle mach-lookup exceptions in
  the `.entitlements`; the Sparkle SPM dependency.
- CI: `scripts/publish_appcast.sh`, `scripts/appcast_upsert.py`, and the appcast steps in
  `.github/workflows/build-and-release.yml`.

## Verify end-to-end
1. Set the secret + public key + Pages, push the `beta` branch twice (two different `github.run_number`s).
2. `https://<owner>.github.io/<repo>/appcast.xml` lists items with `sparkle:edSignature`.
3. Run an older build → within a few seconds it offers the update → Install & Relaunch → new version.
4. Settings ▸ Actualizări: toggle auto-checks off (no prompts); *Toate versiunile…* → install or reinstall; an older row opens its release page.
5. Tamper with a zip → Sparkle refuses it (signature check works).
