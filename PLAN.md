# Couchfin v1 plan

Status: draft, waiting for David's approval. Nothing implemented yet.
Mapped against upstream jellyfin/Swiftfin `main` @ f73445d (2026-12-01), read from a scratch clone.

---

## 1. Architecture summary (upstream Swiftfin today)

### Project
- `Swiftfin.xcodeproj`, file-system-synchronized groups: new files dropped in a synced folder join the target automatically, so the `.pbxproj` stays untouched.
  - `Swiftfin iOS` target syncs `Swiftfin/` + `Shared/` + `Translations/`.
  - `Swiftfin tvOS` target syncs `Swiftfin tvOS/` + `Shared/` + `Translations/`.
  - Two UI-test "Screenshots" bundles. **No unit test target.** Only `SwiftfinMacros/` (local SPM) has tests.
- Deployment: iOS 18.6, tvOS 26.1. CI builds with Xcode 27.1. Local machine: Xcode 27.2 (iOS/tvOS 27.2 SDK).
- Bundle ID: `XcodeConfig/Shared.xcconfig` (`org.jellyfin.swiftfin`) + gitignored `XcodeConfig/DevelopmentTeam.xcconfig`. Trap: iOS **Release** config hard-codes the bundle ID in `project.pbxproj:1373` and does not use the xcconfig.
- `PRODUCT_NAME = Swiftfin` drives the display name (Info.plist uses `$(PRODUCT_NAME)`).
- Dependencies (SPM): jellyfin-sdk-swift 3.4, FactoryKit (DI), Defaults, CoreStore, KeychainSwift, StatefulMacro, Nuke, Pulse, MPVUI, google-cast, others.
- License: **MPL-2.0** (file-level copyleft). Keep all 882 file headers and `LICENSE.md`; modified files stay MPL and the source stays public (your public fork covers that).

### Networking and Jellyfin client
- Single choke point: `Shared/Extensions/JellyfinAPI/JellyfinClient.swift:16-38` `swiftfinConfiguration(url:accessToken:)`.
  - Client = `"Swiftfin \(UIDevice.platform)"`, DeviceId = `"<platform>_<identifierForVendor>"` (not stored), Version = `CFBundleShortVersionString`.
- Built in `UserSession.swift:46-67` (authenticated), `SwiftfinStore+ServerState.swift:29-35` (sign-in), `ConnectToServerViewModel.swift:74-77`, `ServerConnectionManager.swift:76-96` (reachability probe).
- `URLSessionConfiguration.swiftfin` = `.default`, 20 s request timeout. Pulse proxy delegate logs traffic.

### Users and sessions
- `UserSessionManager` (Factory singleton) owns `currentSession: UserSession?`, states `initial/signedOut/signedIn`, `signIn(userID:)`, `signOut(reason:)` (`backgroundTimeout/explicit/authenticationExpired/accountUnavailable`).
- `UserSession` = server + user + `JellyfinClient` + services (`ServerConnectionManager`, `ServerSocketManager`).
- Persistence: CoreStore SQLite (`Swiftfin.sqlite`, V3 generic `AnyData`), accessed through `StoredValues[...]`. Settings via `Defaults` (`SwiftfinDefaults.swift`), per-user `UserKey`.
- Keychain: bare `KeychainSwift()`, no access group. Keys `<userID>-accessToken`, `<userID>-pin`.
- 401 handling: none global. Only `ErrorView` offers "Sign In" which calls `signOut(reason: .authenticationExpired)`.
- Reachability: `ServerConnectionManager` (NWPathMonitor + multi-URL probing, states `connected/unreachable`). No offline mode, no persisted library.

### Patterns
- ViewModels: `@MainActor @Stateful final class X: ViewModel` with nested `Action/State/Event` enums and `@Function` handlers (example `QuickConnectAuthorizeViewModel.swift`).
- DI: FactoryKit `Container` extensions, `@Injected`.
- Navigation: SwiftUI router. `NavigationRoute` statics in `NavigationRoute+*.swift`, `@Router` + `router.route(to:)`. Tabs in `MainTabView.swift`.
- Deep links: `.onOpenURL` → `UserSessionManager.handleOpenURL` → `DeepLink.swift` regex `^(swiftfin|jellyfin)://<serverID>/<userID>/(item|library)/<id>` → opens item detail (no play action).
- App entry: SwiftUI `App`, no AppDelegate, no BGTaskScheduler. `UIBackgroundModes = audio` on both platforms.

### Player
- Engines: AVPlayer and MPV (`MediaPlayerType`), both platforms. Chromecast experimental on iOS.
- `MediaPlayerManager` (singleton) → `MediaSession` per playback → `MediaPlayerItem` (holds `url`, `mediaSource`, `playSessionID`, track maps).
- `MediaPlayerItemResolver.resolve` is the only factory and is fully server-bound (GET item, POST PlaybackInfo, bitrate test, playSessionID).
- **Clean offline seam:** `MediaSession`/`MediaPlayerManager` take an injectable `resolveItem` closure (`MediaPlayerManager.swift:57`, `MediaSession.swift:206`). Both players accept any URL, so a `file://` item works.
- External subtitles: MPV only (`loadExternalTrack`). AVPlayer uses embedded/HLS only.
- Progress: `MediaProgressReporter` → `MediaPlaybackReportQueue` → `reportPlaybackStart/Progress/Stopped`. Failures are only logged (lost offline).

### Now Playing (already exists upstream)
- `Shared/Objects/MediaPlayerManager/NowPlayable/`: `NowPlayableObserver` sets `MPNowPlayingInfoCenter`, registers play/pause/toggle/stop/skip/seek/next/prev/rate/language commands, sets `AVAudioSession` `.playback` + `.moviePlayback`, handles interruptions and route changes, and clears everything on stop.
- Gaps: skip interval hard-coded to 15 s (not tied to the app's jump settings), not verified on tvOS, no `MPNowPlayingSession`.

### Downloads (none)
- Only leftovers: unused `Defaults[.Experimental.downloads]` and `BaseItemDto.canBeDownloaded` (checks the server's `EnableContentDownloading` user policy). No UI, no manager.

### Detail screens and settings
- One unified `ItemView` + `ItemContentGroupProvider` for movie/series/season/episode.
- Action bar: `ItemActionButton` enum + `ItemActionButtons` (`isAvailable`, `view(for:)`), customizable lists persisted in Defaults. Episode rows: `SeriesEpisodeContentGroup+EpisodeCard` (has a context-menu hook).
- Settings: `SettingsView.swift` Form sections; routes in `NavigationRoute+Settings.swift`.

### Home data (for Top Shelf)
- Continue Watching: `ResumeItemsLibrary` → `Paths.getResumeItems`. Next Up: `NextUpLibrary` → `Paths.getNextUp`.
- Images: `BaseItemDto.imageSource(...)` depends on the global current session; Top Shelf needs its own URL builder (`/Items/{id}/Images/{type}?tag=&maxWidth=`).

### iPhone Duo status (upstream)
- Partly ready, unverified. Upstream already ships `Tools/Screenshots/CaptureDuo.sh` (drives the Duo sim hinge).
- Known issues: `RootView.swift:44` locks iPhone-idiom devices to portrait (`UIDevice.isPhone ? .portrait : .all`), `NotchReader.swift:98` uses `UIScreen.main` and `interfaceOrientation`, `UIDevice.isPad` branches in `VideoPlayer.swift:77` and `UIDevice.swift:53`.
- Plan: don't patch upstream UI for Duo (rebase conflicts, and upstream is working on it). New Couchfin screens follow `iphone-duo.md`. Offer an optional Duo migration of upstream code as a separate task.

---

## 2. Cross-phase rules

- **Isolation:** Couchfin code lives in new folders, so it auto-joins targets and rebases cleanly:
  - `Shared/Couchfin/`: both platforms (identity, deep links, shared keychain, Top Shelf context writer).
  - `Swiftfin/Couchfin/`: iOS-only (downloads, auto-download, background tasks).
  - `CouchfinKit/` (new local SPM package, like `SwiftfinMacros/`): pure logic with no UI (download queue state machine, manifest persistence, offline progress store and sync planner, auto-download rules). Unit tests run with `swift test` / `xcodebuild test`, so no hand-built test target is needed in the `.pbxproj`.
- Upstream files edited: only small hooks (a line or a case), listed per phase.
- No new third-party dependencies planned.
- Strings: new user-facing strings go in `Translations/en.lproj/Localizable.strings` (feeds the existing `L10n` generator).
- Errors: server offline → offline mode / queued sync; 401 → existing `signOut(reason: .authenticationExpired)` path; item deleted on server (404 on refresh) → keep the local file playable, mark it "Removed from server", offer delete.
- Before any iOS UI code: run the `app-resizability` skill and walk `app-template/iphone-duo.md`.

---

## 3. Phase 0: repo setup and rebrand

### Prerequisites (David, manual)
- [ ] GitHub fork renamed to `MrDadpool/Couchfin`. **Not done:** repo not found on GitHub (checked 2026-12-01).
- [ ] Local clone in this folder with `upstream` → `https://github.com/jellyfin/Swiftfin`. **Not done:** folder has no git repo.
- Note: `gh` here is signed in as DadMadeAnApp accounts, not MrDadpool. Pushing to `MrDadpool/Couchfin` needs that account's credentials (or the repo under the `DadMadeAnApp` org instead; your call).
- Once the fork exists, I can set up the local clone: `git init`, add `origin` + `upstream`, fetch, check out `main` (this folder already holds PLAN.md and project.md, so a plain `git clone .` won't work).

### Implement
1. **License/attribution:** keep `LICENSE.md` and all headers. Add `NOTICE.md` + a README "About this fork" section: "Couchfin is a fork of Swiftfin by Jellyfin & Jellyfin Contributors (https://github.com/jellyfin/Swiftfin), MPL-2.0. Works with Jellyfin." Keep upstream README credits.
2. **Bundle ID / name:**
   - `XcodeConfig/Shared.xcconfig`: `PRODUCT_BUNDLE_IDENTIFIER = com.dadmadeanapp.couchfin`. Fix the hard-coded iOS Release line (`pbxproj:1373`). Screenshot bundles → `com.dadmadeanapp.couchfin.screenshots`.
   - Display name: add `INFOPLIST_KEY_CFBundleDisplayName`/plist `CFBundleDisplayName = Couchfin`. Keep `PRODUCT_NAME = Swiftfin` (product file, scheme and target names unchanged = fewer rebase conflicts). Your call if you'd rather rename `PRODUCT_NAME` too.
   - `DevelopmentTeam.xcconfig` (gitignored): your DadMadeAnApp LLC team ID. I read it from Xcode's existing signing settings or ask.
   - iOS and tvOS share one bundle ID (same as upstream; one App Store Connect record covers both platforms).
3. **Branding:**
   - New `Resources/CouchfinBranding/` placeholder folder (README + placeholder SVG/PNG at every required size) for your final artwork.
   - iOS: new `AppIcon-couchfin.icon` default (Icon Composer bundle, placeholder). Remove the Jellyfin-logo alternate icon (`AppIcon-dark-jellyfin`) from the picker. Keep or drop the colour variants (your call).
   - tvOS: replace `App Icon & Top Shelf Image.brandassets` layers (front/middle/back, App Store 1280×768, Top Shelf 1920×720 and wide 2320×720) with placeholders.
   - Launch screen: new `couchfin-launch` image (iOS `UILaunchScreen.UIImageName`), tvOS keeps the colour launch.
   - In-app logo: new `couchfin-logo` asset swapped in at `AboutAppView.swift:22,26`, `AppSettingsView.swift:62`, `SettingsView.swift:45`, `SelectUserView.swift:331`, tvOS `SplitLoginWindowView.swift:49`.
   - Fix the tvOS stray plist key `CFBundledisplayTitle = Jellyfin`.
4. **Client identity:** new `Shared/Couchfin/CouchfinIdentity.swift`:
   - `Client = "Couchfin"`, `Version = CFBundleShortVersionString`.
   - `DeviceId` = UUID generated once and stored in the Keychain (`couchfin.deviceId`, `kSecAttrAccessibleAfterFirstUnlock`, in the shared access group from Phase 4 so Top Shelf sends the same ID). Keychain survives app deletion, so the ID is stable per device across reinstalls.
   - `JellyfinClient.swift` reads from it (one-line edits). Add `couchfin` to the `DeviceType.swift:94` regex so admin device lists show the right icon.
5. **Strings:** change the user-facing "Swiftfin" strings to "Couchfin": 8 keys in `en.lproj` + regenerate `Strings.swift`, `ProperNouns.swift:132`, `AboutAppView.swift:31`. Other locales: replace "Swiftfin" in values (268 lines, mechanical).
   - About screen links (`URL.swift:19-23`): repo/issues → `MrDadpool/Couchfin`, license → Couchfin's LICENSE.md, plus a "Based on Swiftfin" link to upstream.
   - Leave internal names (`SwiftfinStore`, `SwiftfinApp`, `SwiftfinDefaults`, `Logger.swiftfin()`, folders, targets, schemes), license headers and cache/log identifiers alone.
6. **URL scheme:** add `couchfin` to `CFBundleURLSchemes` (both plists) and to the `DeepLink.swift:27` regex. Keep `jellyfin`, remove `swiftfin` so Couchfin doesn't steal links meant for real Swiftfin when both are installed.
7. **fastlane / CI:** `fastlane/Fastfile.swift:91` bundle ID → Couchfin. Disable the upstream GitHub Actions TestFlight workflow in the fork (it would fail without upstream secrets).
8. **Distribution doc:** `Documentation/couchfin-testflight.md`, covering archive per platform in Xcode → Organizer → Distribute → TestFlight Internal Only, version/build bumping, adding family testers, and tvOS TestFlight.

### Full "Swiftfin" inventory
I'll produce the full file:line list as `Documentation/couchfin-rebrand-inventory.md` during Phase 0. Counts: 20 user-facing lines (en), 268 locale lines, 13 build/plist items, 24 scheme/ID/URL items, about 130 internal identifiers (unchanged), and 882 license headers (unchanged).

### Xcode / Developer portal (Phase 0)
- App ID `com.dadmadeanapp.couchfin` (automatic signing creates it). Capability: **Access Wi-Fi Information** (upstream entitlement, used for Wi-Fi-based server switching).
- App Store Connect app record (needed even for internal TestFlight). Name must be unique on the store. "Couchfin" may be taken, and the record name can differ from the home-screen name.
- Encryption export: already `ITSAppUsesNonExemptEncryption = false`.

### Verify
- iOS + tvOS simulator builds (Debug) and Release archive builds succeed.
- Server Dashboard → Activity/Devices shows "Couchfin" (you confirm against your server).
- `/verify` before commit. Duo sim smoke test (closed/open/folded/rotated) of launch + sign-in, reporting upstream Duo issues without fixing them.

---

## 4. Phase 1: offline downloads (iOS/iPadOS)

### Design
- **`CouchfinKit` (tested logic):**
  - `DownloadRecord` (Codable): itemID, serverID, userID, quality, state (`queued/downloading/paused/failed/completed/removedFromServer`), bytes, file paths, a snapshot of `BaseItemDto` + chosen `MediaSourceInfo` + subtitle sidecars + artwork paths.
  - `DownloadQueue`: state machine, concurrency limit (default 2), retry with backoff, and pause/resume/cancel transitions.
  - `DownloadStore`: JSON manifest per user at `Application Support/Couchfin/Downloads/<serverID>/<userID>/manifest.json`, atomic writes. Media files sit beside it, and the folder is excluded from backup (`isExcludedFromBackup`).
  - `OfflineProgressStore` + `ProgressSyncPlanner`: queued position/played events per user, merged with the server's `UserData.LastPlayedDate` (newest wins).
- **iOS app layer (`Swiftfin/Couchfin/Downloads/`):**
  - `DownloadManager` (Factory singleton): background `URLSession` (`com.dadmadeanapp.couchfin.downloads`) with the Authorization header per request. Resume data for pause on original files. Relinks tasks on relaunch (`getAllTasks`). `handleEventsForBackgroundURLSession` requires a small `UIApplicationDelegateAdaptor` added to `SwiftfinApp.swift` (iOS).
  - Quality sheet: **Original** (`GET /Items/{id}/Download`, size from `MediaSource.Size`) or **Transcoded** presets (for example 8 / 4 / 1.5 Mbps; estimated size = bitrate × runtime) via `GET /Videos/{id}/stream.mp4` (static=false, h264/aac, chosen audio track). External text subtitles are fetched as sidecars (`/Videos/{id}/{mediaSourceId}/Subtitles/{index}/Stream.srt`). Artwork is saved locally.
  - Buttons: new `ItemActionButton.download` case + `DownloadActionButton.swift` (movie/episode), "Download season" in the season selector/menu, an episode-card context menu item. Shown only when `item.canBeDownloaded` (server policy).
  - **On This Device tab** (iOS, was "Downloads tab"; renamed 2026-12-04): two sections, **Downloads** (from Jellyfin: queue, completed grouped by show → season, storage used vs free, delete one/season/all) and **Files** (device files, §4b).
  - Offline playback: an `OfflineItemResolver` plugged into the existing `resolveItem` seam. It builds `MediaPlayerItem` from the stored `MediaSourceInfo` with a `file://` URL and a local playSessionID, and forces the **MPV** engine for downloads (plays MKV/originals and loads external subtitle sidecars; AVPlayer can't do sidecars here). Audio track: the chosen index is persisted and applied.
  - Offline progress: when the item is a download, a `MediaSessionObserver` records position to `OfflineProgressStore`. The upstream reporter still runs (failures are logged only), and sync happens later.
  - **English audio for downloads (required, 2026-12-04):** playback uses the same `MediaPlaybackPreferences` rule as streaming (Jellyfin Preferred Language → device languages → file default; commentary/AD last; manual pick wins). Original downloads keep every audio track, so the rule runs at play time on the stored `MediaSourceInfo`. Transcoded downloads carry one audio track, so the rule picks it at download time (overridable in the quality sheet).
  - **Resume to the second for downloads (required, 2026-12-04):** `OfflineProgressStore` records on the same triggers as `MediaProgressReporter.reportNow()` (pause, finished seek, app resign-active) plus the 5 s tick and stop. Resume position = newer of the local record and the server's `UserData` (by `LastPlayedDate`). Watched state follows the server's resume window (Dashboard → Playback → Resume), cached from the last online session.
  - Offline mode: if `ServerConnectionManager` reports `unreachable` (or no network) at launch, land on the Downloads tab with an "Offline" banner. When the connection returns, flush the progress queue and refresh metadata (404 → `removedFromServer`).
  - Per-user scoping: everything keyed by serverID + userID. Switching user shows only that user's downloads.
- **Upstream files touched:** `ItemActionButton.swift` (1 case), `ItemActionButtons.swift` (2 switch cases), `MainTabView.swift`/`TabItem.swift` (tab), `SwiftfinApp.swift` iOS (delegate adaptor), `MediaPlayerManager` factory registration (resolver composition), `SeriesEpisodeContentGroup` (menu item).

### Xcode / portal (Phase 1)
- Background mode: none new (background `URLSession` needs no mode).
- `CouchfinKit` local package linked to the iOS target (`.pbxproj` edit, same pattern as `SwiftfinMacros`).

### Tests (CouchfinKit)
- Queue transitions, concurrency cap, retry/backoff, pause/resume/cancel.
- Manifest persistence round-trip, crash-safe write, restart restores queue.
- Per-user isolation.
- Offline progress merge rules and sync ordering.

---

## 4b. Phase 1b: device files (iOS/iPadOS, no server)

Goal: play any video file on the device (Files app, iCloud Drive, AirDrop, Finder file sharing) with English audio by default, watched tracking and resume to the second. Replaces VLC for local files. Decided 2026-12-04.

### Design
- **Getting files in:**
  - "Add Files" button in the Files section → `.fileImporter` (multiple, video types). Files stay where they are; Couchfin stores a security-scoped bookmark.
  - "Open in Couchfin" from Files/AirDrop/share sheet: `CFBundleDocumentTypes` (`public.movie`, `public.audiovisual-content`, plus an imported type for `.mkv`), `LSSupportsOpeningDocumentsInPlace = YES`, handled in `onOpenURL`.
  - Finder file sharing: `UIFileSharingEnabled = YES` gives a "Couchfin" folder in Files/Finder; files dropped there are listed automatically.
- **Works signed out:** a "Files on This Device" entry on the server/user select screen opens the Files section without a session. Signed in, the same files appear under On This Device → Files. One watched list and resume store per device (shared by everyone on that device).
- **Playback:** `LocalFileResolver` builds a `MediaPlayerItem` with a synthetic `BaseItemDto` (name from the file name, stable ID from the file's identity) and a `MediaSourceInfo` with a `file://` URL. Forces **MPV**. After MPV reports tracks, map `MPVMediaTrack` → `MediaStream` (language, title, default, forced, commentary, visual-impaired → AD) and run the same `MediaPlaybackPreferences.selection`, so English wins like everywhere else. External `.srt`/`.ass` next to the file load as sidecars.
- **No server calls:** `MediaProgressReporter`, playback-info, previews and server-only supplements are skipped for local items. Risk: `MediaSession`/`MediaProgressReporter` currently require a `UserSession`. Needs a small seam (optional session or a local reporter); check this first.
- **Progress:** `LocalProgressStore` (CouchfinKit, JSON in Application Support) keyed by file identity (bookmark resource ID + size + modified date), so renames/moves still match. Same triggers as downloads (pause, finished seek, resign-active, 5 s tick, stop). Watched when past 90% or within the last 2 minutes (local rule, no server); manual mark watched/unwatched in a context menu. A "Continue Watching" row tops the Files section.
- **Not on tvOS:** tvOS has no Files app; device files and downloads are iOS/iPadOS only.

### iPhone Duo (required)
- Closed/outer: Files section as a single list; vertical side bar keeps the tab.
- Open/inner: list + detail (file info, tracks, resume) side by side; nothing in the fold.
- Folded (tabletop): player video on top half, controls on bottom half (existing player behaviour, verify with MPV local items).
- Rotated: list reflows; `.fileImporter` sheet checked in every pose.

### Tests (CouchfinKit)
- `MPVMediaTrack` → `MediaStream` mapping, then English pick (default-flagged Japanese + English main + English commentary → English main).
- Progress store: file identity survives rename, watched threshold, newest-wins merge.
- Bookmark refresh when stale.

---

## 5. Phase 2: auto-download next episodes (iOS/iPadOS)

- Per-series rule (stored per user in `CouchfinKit`): enabled, keep N unwatched (default 3), quality, delete watched after X (off/immediately/1 day/7 days).
- Global settings (new "Downloads" settings screen): Wi-Fi only, charging only, storage cap with a warning at 90% of the cap, and a hard stop at the cap.
- `AutoDownloadPlanner` (pure, tested): given series episodes + user data + local records + settings → returns enqueue/delete actions.
- Triggers: app launch, playback finished (`MediaSession` stopped observer), `BGAppRefreshTask` (plan) + `BGProcessingTask` (`requiresNetworkConnectivity`, `requiresExternalPower` when charging-only) to enqueue. Downloads themselves continue in the background URLSession.
- Wi-Fi only: `allowsCellularAccess = false` + `allowsExpensiveNetworkAccess = false` on the session config.
- Episodes come from `Paths.getEpisodes(seriesID, userID, isMissing=false, fields=MediaSources)` and are filtered by `UserData.Played`.

### Xcode / portal (Phase 2)
- Background Modes: **Background fetch** + **Background processing**.
- Info.plist `BGTaskSchedulerPermittedIdentifiers`: `com.dadmadeanapp.couchfin.autodownload.refresh`, `com.dadmadeanapp.couchfin.autodownload.process`.

### Tests
- Planner: N-ahead window, already-downloaded skip, watched deletion after delay, cap enforcement, Wi-Fi/charging gating.

---

## 6. Phase 3: Now Playing and system controls (iOS + tvOS)

Most of this already exists upstream (see §1), so Phase 3 is audit and gap-fill:
1. Audit on device: iPhone lock screen, Control Center, AirPods/BT buttons, CarPlay-less BT car, tvOS Siri Remote + Control Center, both engines (AVPlayer, MPV), and offline downloads.
2. Fill gaps:
   - Skip intervals from the app's jump forward/back settings instead of a fixed 15 s.
   - Episode metadata: series title as artist, `S1E2 · Title` as title, season as album (if missing).
   - Artwork for downloads from the local file.
   - Clean-state check: stop/dismiss clears Now Playing and deactivates the session.
   - Ensure `.longFormVideo` route policy so AirPods' "play" doesn't hand off to Music while paused.
3. Keep edits inside `NowPlayable/` files (a few lines), or add a Couchfin observer if the changes grow.

### Xcode / portal (Phase 3)
- None new (`audio` background mode already on).

---

## 7. Phase 4: Top Shelf (tvOS)

- New target `Couchfin TopShelf` (TV Top Shelf extension), bundle `com.dadmadeanapp.couchfin.topshelf`, created by script with the `xcodeproj` Ruby gem (already pulled in by fastlane), not by hand.
- `TVTopShelfContentProvider` → `TVTopShelfSectionedContent` with two sections: **Continue Watching** (`getResumeItems`) and **Next Up** (`getNextUp`). Landscape thumbs via direct image URLs, progress bars from `UserData.PlayedPercentage`.
- Shared state:
  - App Group `group.com.dadmadeanapp.couchfin`: the app writes `TopShelfContext {serverURL, serverID, userID}` on sign-in, user switch and sign-out (cleared on sign-out).
  - Shared Keychain access group `$(AppIdentifierPrefix)com.dadmadeanapp.couchfin.shared`, listed **first** in the app's `keychain-access-groups`, so the existing `KeychainSwift()` writes land there with no code change (fresh bundle ID, so nothing to migrate). The extension reads the token + DeviceId from it.
- Deep links: `couchfin://<serverID>/<userID>/item/<id>` (display) and `.../item/<id>/play` (play/resume). `DeepLink.swift` gains a play destination that calls the existing `PlayMediaAction` with resume position.
- Refresh: the app calls `TVTopShelfContentProvider.topShelfContentDidChange()` on user change and on `reportPlaybackStopped`/progress milestones.
- Errors: no session or 401 → empty Top Shelf (falls back to the static Top Shelf image). Server offline → empty.

### Xcode / portal (Phase 4)
- App IDs: `com.dadmadeanapp.couchfin.topshelf`.
- App Group `group.com.dadmadeanapp.couchfin` registered and enabled on both app + extension.
- Keychain Sharing capability on app + extension (group `com.dadmadeanapp.couchfin.shared`).
- Entitlements files: new `Swiftfin tvOS/Resources/Couchfin-tvOS.entitlements`, `Couchfin TopShelf/TopShelf.entitlements`.
- The extension is embedded in the tvOS app (the script sets this up).

---

## 7b. Phase 5: other media sources (iOS + tvOS), after Phase 1 downloads

Decided 2026-12-04: support Emby, Plex, network shares (SMB/WebDAV) and DLNA/UPnP alongside Jellyfin.
Every source keeps the Couchfin rules: English-first audio, resume to the second, watched state,
next-episode autoplay, tabletop reflection, iPhone Duo layouts. Testing happens on David's home
network (no servers reachable from work), so each source ships behind a build he can try at home.

Order (cheapest and closest first):
1. **Network shares (SMB/WebDAV):** browse a NAS/PC folder; play through the device-file path
   (`LocalFileResolver`, probe, `LocalEpisodeQueue`). Saved shares + credentials in the Keychain.
2. **Emby:** reuse the Jellyfin client. Detect the server product from public system info; stop the
   Jellyfin 10.x version check from flagging Emby 4.x; hide Jellyfin-only features (trickplay, media
   segments, Quick Connect); fix endpoint differences found in testing.
3. **DLNA/UPnP:** discover servers on the Wi-Fi (SSDP), browse ContentDirectory, play like shares.
4. **Plex:** new backend. plex.tv PIN sign-in, server discovery, library + playback API translated
   into the app's item types (same seam as device files: `MediaSession.ItemResolver`), progress and
   watched sync back to Plex.

Architecture to settle in a plan review before coding: a `MediaSource` layer so the tabs, item
views and player stop assuming a Jellyfin `UserSession`.

### iPhone Duo (required)
Server pickers, share browsers and sign-in screens follow the same Duo rules as the rest of the app
(system containers, vertical bars on the outer display, every pose tested).

## 8. Jellyfin endpoint behaviour to check on your server's `/api-docs/swagger`

1. `GET /Items/{id}/Download`: needs the user's "Allow media downloading" policy (else 403). Does it send `Content-Length` and honour `Range` (needed for pause/resume)?
2. `GET /Videos/{id}/stream.mp4?static=false&...`: progressive transcode. Expected: no `Content-Length`, no `Range` support. So transcoded downloads show indeterminate progress, and pause = cancel + restart. Also needs the "Allow video transcoding" policy. Check whether your server version has a better transcode-to-file endpoint.
3. Subtitle sidecars: `GET /Videos/{itemId}/{mediaSourceId}/Subtitles/{index}/Stream.{format}`: confirm the route on your version.
4. Offline progress sync: `POST /UserItems/{itemId}/UserData` (`UpdateItemUserData`, 10.9+) vs `POST /UserPlayedItems/{id}` + `reportPlaybackStopped`. Which one sets `PlaybackPositionTicks` and `LastPlayedDate` without creating a fake "now playing" session?
5. DeviceId shared by several family users on one device: does signing in user B revoke user A's token for the same DeviceId on your server version? Swiftfin already shares one DeviceId across users, but confirm with two family accounts.
6. `GET /Shows/NextUp` / `GET /UserItems/Resume` parameters for Top Shelf (`enableResumable`, `nextUpDateCutoff`). Fine on 10.10+, but confirm.
7. Minimum server version Swiftfin enforces (`serverVersionWarning`) vs your server.

---

## 9. Decisions needed from David (before Phase 0)

1. Fork location: `MrDadpool/Couchfin` (as written) or `DadMadeAnApp/Couchfin` (your global default)? And confirm I may set up the local clone once the fork exists. - MrDadpool/Couchfin and confirmed
2. Version numbering: start Couchfin at `1.0 (1)` on both platforms, or keep upstream numbers? - Start 1.0
3. Alternate iOS icons: drop all colour variants (single Couchfin icon), or keep a picker with Couchfin placeholders? - i don't know, you decide
4. `PRODUCT_NAME`: keep `Swiftfin` internally (recommended, display name still "Couchfin") or rename everything? - This is Couchfin, wtf would we use a different name?
5. Downloads placement: new **Downloads tab** (recommended; offline mode lands there) vs a Settings entry. - approved. 2026-12-04: renamed **On This Device** tab with Downloads + Files sections.
7. (2026-12-04) Device files: play signed out too (one shared watched list per device). English audio + resume to the second required for downloads and device files.
6. Transcoded presets: 8 / 4 / 1.5 Mbps OK? - sure?
