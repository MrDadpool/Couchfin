# Couchfin v1 plan

> 2026-12-08: the codebase was renamed Swiftfin → Couchfin (folders, project, types). Paths below written before that say `Swiftfin/`; read them as `Couchfin/`. See Documentation/couchfin-rebrand-inventory.md.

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
- **Saved data (rule, 2026-12-09):** never rename or move a saved-data name (database file, defaults suites, keychain owner, stored-value keys or owner IDs) without a migration that moves or deletes **everything** keyed to it, including per-server and per-user suites named by ID. The 2026-12-08 rename emptied the server list but left per-server connection records holding a LAN URL; re-adding the server over Tailscale then used the stale URL and timed out (fixed in 9da24a31: adding a server clears its old connection records). Any change to saved-data names gets a device test: install over the previous build, then add the same server by a different address.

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

## 3b. Phase 0.5: native macOS app (before Phase 1)

Decided 2026-12-04: a **native macOS SwiftUI app** (not Catalyst, not "Designed for iPad"), built **before** Phase 1 downloads so downloads ship for iPhone, Apple TV and Mac together. Eng-reviewed 2026-12-04 (decisions D2–D10 below and in the review report at the end of this file).

### Facts (mapped and verified 2026-12-04)
- `Shared/`: 724 Swift files, **95 use UIKit** (42 `import UIKit`). The heaviest are `Views/VideoPlayer` (9), `Objects/MediaPlayerManager` (7), `Views/SettingsView` (6), `Extensions/JellyfinAPI` (5) and `Components/PreferencesView` (5). Ten more are `UI*` extensions (UIImage, UIColor, UIDevice, UIApplication…).
- There is no `#if os(macOS)` anywhere in app code. The **Engine** package already provides public `PlatformView`/`PlatformViewRepresentable`/`PlatformViewControllerRepresentable` aliases with an AppKit branch (`Engine/PlatformTypealias.swift`). Seven files already use them but implement `makeUIView` with UIKit types (Shared: `BlurView`, `FadeContentTransitionView`, `FastSVGView`, `EmptyHitTestView`, `HourMinutePicker`; iOS/tvOS: `GestureView`, `UnmaskSecureField`), so each needs an AppKit body or a Mac exclusion.
- Navigation (`Shared/Coordinators/`) is SwiftUI, **but** `NavigationInjectionView.swift:105` presents full-screen routes (the player) with Transmission `.presentation`, and Transmission is `#if os(iOS)`. Mac needs its own branch.
- Leaks: UIApplication lifecycle notifications (`Notifications.swift:165-184`), `openSettingsURLString`, `UIApplication.shared.open`, UIImage in image upload, `AppTheme` dynamic `UIColor`, and UIImage in 4 `MediaPlayerManager` files (`PlaybackTemporaryFiles`, `PreviewImageProvider`, `NowPlayableMetadata`, `NowPlayableObserver`).
- English-first audio and track defaults live in Shared (`MediaPlaybackPreferences`, used by `MediaPlayerItemPreferences`), so the Mac player gets them by reusing `MediaPlayerManager`.
- The player container (`Shared/Views/VideoPlayer/Container/`, 2,851 lines) is a `UIViewController` with UIKit views, gestures and animation. **It does not port.**
- Packages: everything supports macOS **except** google-cast (Chromecast), LNPopupUI/Controller (iPhone mini-player bar), Mantis (photo crop), TVOSPicker (tvOS), and Transmission's presentation APIs (iOS only despite listing macOS).
- mpv: `Libmpv.xcframework` ships `macos-arm64_x86_64`. MPVUI's Mac Picture in Picture **dlopens the private `PIP.framework`** (`_MPVUIPictureInPicture/MPVMacPiP.m:39`) and is linked into every macOS build (`Vendor/MPVUI/Package.swift:60`): not allowed on the Mac App Store (Guideline 2.5.1). Public sample-buffer PiP exists on macOS 12+ (`AVPictureInPictureController_AVSampleBufferDisplayLayerSupport.h:108-119`); MPVUI only uses it on iOS.
- `LocalMediaLibrary` is `@MainActor` and scans synchronously; bookmarks are created without `.withSecurityScope`.

### Design
- **Target:** new `Couchfin macOS` app target syncing `Shared/` + `Couchfin macOS/` + `Translations/`. Files that cannot run on Mac are left out with synchronized-group **membership exceptions** (listed in the target, reviewed in one place) rather than `#if` around whole files.
- **Platform shims (2 files in `Shared/Couchfin/Platform/`):** `Platform.swift` (`PlatformImage`, `PlatformColor`) and `PlatformApp.swift` (`openURL` helper, app-lifecycle notification names mapped to `NSApplication`). View representables use **Engine's existing aliases** (D2); the seven existing users get AppKit bodies or exclusions. Small `#if canImport(UIKit)` edits in leaking Shared files switch them to these names.
- **Navigation:** a macOS branch in `NavigationInjectionView` (like the tvOS one). Player routes open a player **`WindowGroup`** via `openWindow` instead of a full-screen cover.
- **Shell:** `NavigationSplitView`: sidebar (Home, libraries, On This Device, Search) → content → detail. Reuses Shared item views, library grids and view models where they compile. The **main window** restores on relaunch; the **player scene has restoration disabled** (D10).
- **Player (`Couchfin macOS/Player/`, SwiftUI, D2):** `MacPlayerView`, `MacPlayerControls`, `MacPlayerCommands` on the existing `MediaSession`/`MediaPlayerManager`.
  - Video: MPVUI macOS view (`.sampleBuffer` output); AVPlayer through `AVPlayerView`.
  - Controls: hover-revealed controls; keyboard via `.onKeyPress`/`.commands` (space, ←/→ 10 s back, `[`/`]` speed, F full screen, M mute, ⌘↑/↓ volume); menu bar Playback commands; native full screen.
  - Picture in Picture (D3, D9): AVPlayer via `AVPlayerView`. mpv via a **vendored MPVUI patch**: drop `_MPVUIPictureInPicture` from macOS builds and enable public sample-buffer PiP on macOS. Tracked as its own M2 item; if it is not ready, M2 closes and it lands by M4. Public APIs only.
  - Next-episode autoplay from the existing `MediaPlayerQueue`, including `LocalEpisodeQueue`. Same English-first audio and resume-to-the-second rules as iOS.
- **On This Device (Mac):** move the platform-neutral parts of `Swiftfin/Couchfin/LocalFiles/` (library, probe, episode queue, folders) to `Shared/Couchfin/LocalFiles/` (excluded from tvOS).
  - Folders are added with an open panel or drag and drop, kept as **security-scoped bookmarks (`.withSecurityScope`)**, with access held per folder (start once, stop on remove). iOS bookmarks are not reused or synced to Mac.
  - `LocalFolderID` is generalized to one tree case for any root (Couchfin Documents or a bookmarked folder), so Mac folders show their real nesting and iPhone keeps its current grouping.
  - Scanning runs **off the main thread** (D7) on both platforms; lists fill in as scans finish.
  - Unreachable folder (D5): stays listed, dimmed "unavailable", with **Locate…** and **Remove**; it returns by itself when the drive comes back; watch progress is kept; stale bookmarks are refreshed when they still resolve.
  - Finder **"Open With → Couchfin"** (D8) plays the file at once and offers "Allow access to this folder for next episode and subtitles" (open panel preset to the parent). Once allowed, the folder is bookmarked and autoplay/sidecar subtitles work.
- **Not on Mac v1:** Chromecast, the mini-player bar, photo crop/upload, iPhone Duo/tabletop, haptics, admin dashboard (revisit later).
- **Sandbox:** App Sandbox + outgoing network + user-selected read-only files + app-scoped bookmarks. Hardened runtime. Server discovery (UDP broadcast) must be checked under the sandbox in M0.

### Milestones (each ends with iOS, tvOS and macOS builds clean and a commit; Mac is built at milestone gates only, D4)
1. **M0 skeleton:** Mac target and exclusions, 2 shim files, Engine-alias files fixed or excluded, `MediaPlayerManager` UIImage → `PlatformImage`, macOS `NavigationInjectionView` branch, test target (D6). The Mac app launches to server connect / sign in; discovery works sandboxed.
2. **M1 browse:** Home, libraries, item detail, search, settings.
3. **M2 player:** player `WindowGroup` + `openWindow` routing; mpv + AVPlayer; controls, keyboard, menu commands, full screen; AVPlayer PiP; resume reporting; autoplay. **M2b:** mpv public PiP patch (may slip to M4, D9).
4. **M3 device files:** shared LocalFiles move, generalized folder tree, background scan, security-scoped folder bookmarks, unavailable state, Finder Open With + folder-access offer, resume and autoplay.
5. **M4 polish:** main-window restoration, App Store assets and review checklist, mpv PiP if it slipped.

### M0 as built (2026-12-08)
- Target `Couchfin macOS` compiles `Couchfin macOS/` + `Shared/` + the iOS folder `Swiftfin/` + `Translations/`. Including the iOS SwiftUI folder (128 files, ~10 UIKit-heavy) gives Mac the per-platform pieces shared code needs (view helpers, settings, LocalFiles) without moving files; this replaces the planned LocalFiles move for now.
- Exclusions live in `Tools/Couchfin/MacExclusions.txt`; run `python3 Tools/Couchfin/sync_mac_exclusions.py .` after editing it (it also re-creates exception sets Xcode drops when it re-saves the project).
- Instead of `Platform.swift`/`PlatformApp.swift`, the Mac target supplies the UIKit names shared code uses (`Couchfin macOS/Platform/UIKitCompat.swift`: `UIImage`=`NSImage`, `UIColor`, `UIDevice`, traits, `UIApplication` lifecycle names and `open`, accessibility) plus Mac versions of excluded UIKit views (`MacComponents.swift`: BlurView, FastSVGView, ThemePreferencesModifier, HourMinutePicker, SplitLoginWindowView, EPG/log placeholders). Shared files mostly only changed `import UIKit` → `import SwiftUI` (same on iOS); a few got `#if !os(macOS)` (AVAudioSession, zoom transition, external metadata) or `#if !os(tvOS)` (Mac takes the iOS branch).
- `NavigationInjectionView` has a macOS branch (T1): sheets, and full-screen routes as a large sheet until the M2 player window.
- `Couchfin macOS/Player/MacVideoPlayer.swift`: M0 player root (video + click/space play-pause, Esc closes) and an AppKit AVPlayer surface. M2 replaces it.
- Verified: iOS, tvOS and macOS build; Mac app (unsigned, unsandboxed, temp home) launches to the welcome screen and opens server connect. Not verified: sandboxed run, LAN discovery under the sandbox (T4), sign-in.
- Left in M0: Mac test target (T6); T4 sandbox discovery check (David runs the signed Mac build from Xcode).

### Xcode / portal (Phase 0.5, David)
- Create the macOS platform on the existing App Store Connect record (shared bundle ID; once two platforms are approved, universal purchase can't be undone). Check the "iPhone and iPad Apps on Apple Silicon Macs" availability setting. Archive only from Xcode; David uploads via Organizer.

### Tests
- **Mac test target (Swift Testing, hosted by the Mac app, D6):** `LocalFolders` `contents(of:)` (root→Documents nesting and root→picked files: iPhone regression, CRITICAL; bookmarked-folder nesting; unwatched counts), `LocalEpisodeName` parsing (S01E02, 1x02, Episode 2, `[Grp] Show - 02 [1080p]`, no match), bookmark resolve ok / stale→refreshed / failure→unavailable using temporary folders. Moves into `CouchfinKit` when Phase 1 lands.
- Manual Mac QA per milestone: discovery + sign in sandboxed, browse, play mpv + AVPlayer, keyboard, full screen, PiP (check for cropping), device folders incl. unplugged drive, Open With, autoplay, relaunch. iPhone and Apple TV smoke test that nothing regressed (shared-file edits). Test plan: `~/.gstack/projects/Couchfin/davidmartinez-main-eng-review-test-plan-20261204-162237.md`.

### Decisions (David, 2026-12-04)
- Distribution: **Mac App Store** (App Sandbox required).
- Bundle ID: **shared `com.dadmadeanapp.couchfin`** (universal purchase with iPhone, iPad and Apple TV).
- Minimum: **macOS 27**.
- Eng review: D2 smaller arrangement · D3 public-API PiP only · D4 Mac builds at milestones only (accepted shortcut) · D5 unavailable-folder state · D6 Mac test target now · D7 background scan · D8 Open With folder-access offer · D9 mpv PiP may slip to M4 · D10 restore main window only.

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

### Decisions (David, 2026-12-09)
- Scope: **iPhone/iPad first.** `CouchfinKit` stays platform-neutral so the Mac app gets downloads after its player (M2). No downloads on Apple TV.
- Network: **Wi-Fi only by default**; a "Download over cellular" setting turns cellular on. Queued items wait for Wi-Fi (`allowsCellularAccess` / `allowsExpensiveNetworkAccess` false; Low Data Mode respected via `allowsConstrainedNetworkAccess`).
- Quality: **sheet every time** (Original or 8 / 4 / 1.5 Mbps), preselected to the last choice.
- Storage: **keep 5 GB free.** A download that would leave less than 5 GB free does not start, and a running one pauses with "Not enough space".

### iPhone Duo (required)
- Closed/outer: On This Device is one list (Downloads section, then Files); the tab stays in the vertical side bar. Quality sheet uses the system sheet (its bars go vertical by default); every toolbar item is a `Label` (title + symbol).
- Open/inner: Downloads list and the selected show/season or download detail side by side (`NavigationSplitView`, collapses to one pane on the outer display); nothing in the fold. Storage bar and queue rows size from the view, not the screen.
- Folded (book/tabletop): offline playback uses the existing player tabletop layout (video top, controls bottom); verify with a downloaded file.
- Rotated: lists reflow; quality sheet, delete confirmations and the context menus checked in every pose. Download/progress buttons on item detail keep working when the app resizes mid-download (progress state lives in `DownloadManager`, not the view).
- Before UI code: run `app-resizability`, walk `app-template/iphone-duo.md`. QA lists any pose not tested.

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

## 7c. Plex (full app mode), planned 2026-12-11

**Dropped 2026-12-15 (David):** Plex's terms block an App Store release. All Plex code removed on branch `lgpl-player`; the plan below is kept for history.

Decided 2026-12-11: Plex works like Jellyfin and Emby. Sign in, then the whole Couchfin UI (home rows, posters,
item pages, player, downloads, Now Playing) runs on a Plex server. No Plex server exists yet; David installs
Plex Media Server later (OTHERLAND is the obvious host). Build against Plex's docs; confirm the UNCONFIRMED
items below on a real server before calling any milestone done.

### Facts (primary sources, 2026-12-11)
- PIN sign-in: `POST https://plex.tv/api/v2/pins` (`strong=true`, `X-Plex-Product`, `X-Plex-Client-Identifier`,
  `Accept: application/json`) gives `id` + `code`; open `https://app.plex.tv/auth#?clientID=…&code=…&context[device][product]=Couchfin`;
  poll `GET https://plex.tv/api/v2/pins/{id}` (about 1/s) until `authToken` is set. Check a token with
  `GET https://plex.tv/api/v2/user` (200 valid, 401 invalid). Source: forums.plex.tv/t/authenticating-with-plex/609370.
- Client identifier: generated once, stored, reused. App name shows in the user's Authorized Devices.
- Servers: `GET https://clients.plex.tv/api/v2/resources?includeHttps=1&includeRelay=1&includeIPv6=1`; each server has
  an `accessToken` and connections (`uri` on `*.plex.direct`, `local`, `relay`). Prefer local, relay last. Source: developer.plex.tv/pms/.
- Library: `/library/sections`, `/library/sections/{id}/all`, `/library/metadata/{ratingKey}` (Media → Part with `key`,
  `size`, `container`), `/library/metadata/{id}/children`, `/allLeaves`. Paging `X-Plex-Container-Start/Size`.
  `Accept: application/json` for JSON. PMS answers 503 + `Retry-After` while starting.
- Plex: community clients are not reviewed or approved by Plex (developer.plex.tv).
- A JWT device-token flow exists (staff post, Oct 2025; 7-day tokens, refreshable). Start with the classic token; revisit if
  Plex retires it.
- UNCONFIRMED (check on the real server): Stream fields (`languageCode`, `streamType`, `forced`, `default`, `selected`),
  direct-play URL `{uri}{Part.key}?X-Plex-Token=…`, continue-watching hub path, timeline/scrobble/unscrobble paths and
  params, whether owned-server `accessToken` equals the account token, Plex Pass needs for remote playback.

### Approach options
1. **Plex bridge inside the Jellyfin client (recommended).** The app keeps talking "Jellyfin". A `PlexBridge`
   answers the Jellyfin requests the UI makes, from Plex calls, and returns Jellyfin DTOs (`BaseItemDto`,
   `MediaSourceInfo`, `UserItemDataDto`). Same idea as Emby (`EmbyRequestAdapter`), one level deeper: Emby only
   rewrites paths; Plex needs translated responses.
   - Hook: `JellyfinClient(sessionConfiguration:)` accepts a `URLSessionConfiguration`; a `PlexBridgeURLProtocol` in
     `protocolClasses` serves the API requests in-process. Image and stream URLs (built by `client.url(with:)`, loaded by
     Nuke and mpv, not by the client session) get a full-URL rewriter in the vendored SDK (today's `urlPathRewriter`
     only swaps the path) that points them at the real Plex image transcoder / Part URL with the server token.
   - Unsupported endpoints answer 404/empty so the UI hides them (admin dashboard, Live TV, trickplay, media segments,
     Quick Connect, remote search, SyncPlay, plugins, user admin), gated by a `server.isPlex` check like `isEmby`.
   - Pros: no screen rewrites, upstream rebases stay clean, Jellyfin/Emby paths untouched. Cons: a translation layer to
     keep correct; Jellyfin query semantics (filters, sort, fields) only partly map.
2. **Loopback facade server.** Same translation, but as an HTTP server on 127.0.0.1 so images/streams work by
   redirect. Rejected for now: background downloads (`nsurlsessiond`) cannot reach the app's loopback when it is
   suspended, extra lifecycle, port handling. Option 1 covers images/streams with the URL rewriter.
3. **`MediaSource` protocol refactor** under every view model (PLAN §7b note). Rejected: weeks of churn in upstream
   code, every rebase conflicts, risk to Jellyfin paths.

### Design (option 1)
- **Sign-in:** the server-connect screen gets "Sign in with Plex" next to the address field. PIN flow opens the
  auth page (ASWebAuthenticationSession or the in-app browser), polls, then lists the account's servers; the person
  picks one (Plex Home users: pick a profile, PIN if set). Stored like a Jellyfin server: `ServerState` with a Plex
  flag, account token + server token in the Keychain (never in logs), client identifier in app storage.
- **Connections:** Plex's connection list feeds the existing address failover (home / Tailscale / relay last).
- **IDs:** Jellyfin IDs are strings; Plex `ratingKey` maps 1:1 (prefixed `plex-` to avoid collisions with saved
  Jellyfin data). Library section IDs likewise.
- **Endpoint map (core):** `getPublicSystemInfo` (product "Plex"), `getUsers/getUserByID` (Plex account/home user),
  `getUserViews`/`getMediaFolders` → sections, `getItems` (by parent, type, sort, limit, recursive, search term,
  IDs) → `/all`, `/children`, `/allLeaves`, search; `getItem` → `/library/metadata`; `getSeasons`/`getEpisodes` →
  `/children`; `getResumeItems` + `getNextUp` → continue-watching / on-deck hub; `getLatestMedia` → recently added;
  `getSimilarItems` → related hub; `getPersons/getGenres/getStudios` → tag lists; `getPostedPlaybackInfo` → Media/Part
  /Streams as `MediaSourceInfo` (direct play only, MPV forced); `reportPlaybackStart/Progress/Stopped` → timeline;
  `markPlayedItem/markUnplayedItem` → scrobble/unscrobble; `updateItemUserData` → timeline/scrobble;
  `markFavoriteItem` → unsupported (hidden); `getItemImage/getUserImage` → URL rewrite to Plex photo transcoder.
- **Playback:** direct play of the Part URL with the server token in mpv (Plex Part URLs serve the original file;
  MKV/HEVC etc. play in mpv). English-first, resume to the second, watched rule, next episode and tabletop all come
  free from the shared player once `MediaSourceInfo` streams carry languages. Transcoding: not in v1 (option for
  remote/low bandwidth later via Plex's universal transcoder).
- **Downloads:** Original quality only in v1 (Part URL with token, resolved before handing to the background
  session); transcoded downloads later. Offline progress sync reuses the planner, sending Plex timeline/scrobble.
- **Hidden on Plex:** Quick Connect, admin dashboard, Live TV, SyncPlay, trickplay previews, media segments (Plex
  intro markers could map later), remote subtitle search, item editing, favorites.

### Milestones
- P0: Plex client in CouchfinKit (no UI): PIN auth, resources, library/metadata DTOs, JSON fixtures, mapping
  unit tests (Plex JSON → `BaseItemDto`/`MediaSourceInfo`). No server needed.
- P1: Sign-in UI + server pick + stored session; bridge answers home/library/item endpoints; images.
- P2: Playback + progress/watched sync; English-first verified with a multi-audio file.
- P3: Downloads (original), offline sync, Now Playing artwork; tvOS build and sign-in; Top Shelf stays in the Apple TV block.
- Each milestone: iOS, tvOS, macOS builds clean; real-server test by David at home once PMS is installed.

### iPhone Duo (required)
Plex sign-in (PIN screen, server picker, Home user picker) follows the same Duo rules: closed outer display with
vertical side bar, open inner with nothing on the fold, tabletop, rotated; ASWebAuthenticationSession sheet checked
in every pose. All other screens are the existing ones.

### Tests
CouchfinKit: PIN response parsing, resource/connection ranking (local > remote > relay), Plex JSON → Jellyfin DTO
mapping for movie/show/season/episode with fixtures, stream language mapping (`eng`/`en`, forced, default), ID
prefixing round-trip, timeline/scrobble request building.

### Resume here (P0 done, P1 next), paused 2026-12-11
Built (uncommitted), approach changed from the PIN-screen design above to reuse existing screens:
- `CouchfinKit` target `CouchfinPlex` (depends on `../Vendor/jellyfin-sdk-swift`): `PlexModels` (lenient Plex JSON),
  `PlexMapper` (Plex → `BaseItemDto`/`MediaSourceInfo`/`MediaStream`/`UserItemDataDto`; image tag = Plex image path),
  `PlexBridge` (+Account, +Library, +Playback: Jellyfin path router → Plex calls), `PlexURLRewriter` (image URLs →
  `/photo/:/transcode` with token), `PlexBridgeURLProtocol` + `URLSessionConfiguration.plexBridge(from:)`.
- Sign-in reuses Jellyfin screens: Quick Connect = plex.tv/link PIN (secret `plexpin-{id}`); username/password =
  plex.tv `/api/v2/users/signin`. Server token comes from `clients.plex.tv/api/v2/resources` for this machineIdentifier.
- Token + device ID read from the SDK's `Authorization: MediaBrowser …` header; server = request origin.
- Tests: `swift test --filter CouchfinPlexTests` 30/30 pass (fake Plex transport + JSON fixtures). Not run on a real Plex.

2026-12-14: P1 steps 1-8 BUILT (3 platforms build, not committed, not run against a real Plex). Done as listed below,
plus: probe of saved Plex addresses goes through the bridge; Plex downloads are always the original file
(`DownloadRequests.effectiveQuality`), sidecars use the stream's `deliveryURL`, artwork uses the image tag via
`PlexURLRewriter`. Next: install a Plex server and test sign-in (plex.tv/link + password), home, play, download.

P1 app wiring (done 2026-12-14):
1. SDK patch: `JellyfinClient.urlRewriter: (@Sendable (URL) -> URL?)?` applied at the end of `url(with:)`; set to
   `PlexURLRewriter.rewrite(_:token:)` for Plex.
2. `ServerState.isPlex` (`publicInfo.productName == PlexBridge.productName`); Settings label "Plex"; version check
   (`CouchfinStore+ServerState.swift` ~L127) returns true for Plex; splash screen empty for Plex.
3. Use `.plexBridge(from: .couchfin)` session config in `UserSession.client`, `ServerState.client`,
   `ServerConnectionManager.test` (add isPlex param; `evaluate` knows the server).
4. `ConnectToServerViewModel`: when `/System/Info/Public` fails, probe Plex `/identity` (port 32400); on success
   save server with the bridge's PublicSystemInfo.
5. Gate: no websocket (`ServerSocketManager`), no media segments (`MediaSegmentObserver`), Quick Connect text says
   "go to plex.tv/link".
6. Player: force mpv for Plex in `VideoPlayer.swift` onAppear; `MediaPlayerItemResolver.streamURL` uses
   `directStreamURL` for `isEmby || isPlex`.
7. Link `CouchfinPlex` product into iOS/macOS/tvOS targets in pbxproj (Xcode closed; recommended settings memory).
8. Build 3 platforms; then P3 downloads (`DownloadRequests.swift` builds its own URL: use part key + token).
UNCONFIRMED on a real server: `/library/onDeck` for resume/next up, `inProgress=1` filter, `/hubs/search`,
`/:/timeline` params, users/signin form, non-strong PIN at plex.tv/link.

## 7d. Anime/TV tracking (decided 2026-12-14, building)

Goal: keep, long term and in iCloud, where David is in every series he watches, what he finished, what he wants to
watch, and when new episodes come out; get told when one airs and when it reaches his server.

**Changed 2026-12-15 (David): AniList removed.** Its API terms ban use in "anime and manga list or tracker services". Kitsu, MyAnimeList, AnimeSchedule.net need written permission for commercial use, TMDB and TheTVDB a paid license. TVmaze (CC BY-SA, credit link in the app) is the only catalog; it lists many anime. T4 sync and T5 seasonal anime below need a permitted source first. Details in project.md.

Decisions (David, 2026-12-14): iCloud is the main store; optional sync with AniList, Trakt, Simkl. Show info and air
dates from TVmaze (TV, no key) + AniList (anime, GraphQL, no key). New episodes: air-date calendar, notify on release,
notify when on the server then auto-download. Own tab. Plex first (done 2a664f5c).

Checked 2026-12-14: TVmaze `/search/shows?q=`, `/shows/{id}?embed=nextepisode` (`_embedded.nextepisode`, absent when
none scheduled), `/shows/{id}/episodes` (season, number, airstamp). AniList `POST https://graphql.anilist.co`
`Page.media(search:, type: ANIME)` with `nextAiringEpisode { airingAt episode }`, `episodes` (null while airing),
`status` (RELEASING, FINISHED, NOT_YET_RELEASED), `coverImage.large`; rate-limit headers exposed.

Build order:
- T1 (this pass): SwiftData store `TrackedShow` (CloudKit-safe: no unique attributes, every property defaulted),
  container with `cloudKitDatabase: .automatic` (local until the iCloud capability exists, syncs after). Catalog
  clients (TVmaze, AniList). Tracking tab (iOS + Mac): Watching / Want to Watch / Completed / Upcoming; search TV or
  anime and add; show page with status, progress (season + episode for TV, episode of total for anime), next episode,
  notify toggle. Local notification at each tracked show's next air time; refresh on launch/foreground.
- T2: David adds iCloud (Signing & Capabilities → iCloud → CloudKit, container `iCloud.com.dadmadeanapp.couchfin`)
  and Background Modes → Remote notifications, for iPhone and Mac. Then check sync between Duo and Mac.
- T3: link a tracked show to the server's series (match by TVDB/TMDB id or title + year); watching on the server moves
  progress; "on your server" notification and auto-download through the existing auto-download rules.
- T4: optional sync: AniList (OAuth implicit grant, needs a client ID David registers), Trakt (OAuth device code,
  client ID + secret), Simkl (PIN flow, client ID). Two-way: progress and list status.
- T5: discovery: trending/seasonal anime (AniList), popular/upcoming TV (TVmaze schedule), recommendations.
- Duo: lists and the show page are system List/Form in a NavigationStack; toolbar items have title + symbol; Upcoming
  uses the same list. Test closed, open, folded, rotated on the Duo sim.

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

---

## Eng review of §3b (2026-12-04, /plan-eng-review)

Scope Challenge: scope accepted as-is (D2 chose a smaller file arrangement, same features). Reality rows 7/7 (`PLAN_REALITY: phase=eng rows=7/7 missing=none verdict=complete`), 0 unverified premises. Premise P2 ("aliases only in MPVUI") was false; P5/P6 found the private-API PiP.

### Findings and dispositions
| ID | Sev | Finding | Disposition |
|---|---|---|---|
| F1 | P1 | MPVUI Mac PiP dlopens private `PIP.framework` (2.5.1) | D3: public sample-buffer PiP; D9: may slip to M4 |
| F2 | P3 | Plan claimed Platform aliases only in MPVUI; Engine has public ones | D2 (use Engine aliases) |
| A1 | P2 | Mac exclusion list hand-synced; repo declares no checks | D4: Mac built at milestones only (shortcut, decision `24aa05c3`; upgrade when a Mac break is found late twice or CI is added) |
| A2 | P2 | UDP server discovery under sandbox unverified | Accepted: M0 test |
| A3 | P3 | No behavior for stale/unreachable bookmarks | D5: unavailable state + Locate…/Remove |
| Q1 | P2 | Bookmarks lack `.withSecurityScope` | Accepted (routine, M3) |
| Q2 | P2 | `LocalFolderID` can't nest outside Documents | Accepted: one generalized tree case (M3) |
| Q3 | P3 | LocalFiles moved to Shared would enter tvOS | Accepted: tvOS exclusion |
| T* | — | 19 test gaps (7 unit, 12 manual E2E), 0 tests exist | D6: Mac Swift Testing target now |
| P1 | P2 | `LocalMediaLibrary` scans on the main actor | D7: background scan |
| P2 | P3 | Security-scoped access held per file | Accepted: per folder (M3) |
| O1 | High | Nav root uses iOS-only Transmission `.presentation` | Accepted: macOS branch + `openWindow` (M0/M2) |
| O2 | High | 7 Engine-alias files implement UIKit bodies | Accepted: AppKit bodies or exclusions (M0) |
| O3 | High | Open With can't autoplay under sandbox | D8: folder-access offer |
| O4 | Med | Plan body contradicted D2–D7 | Accepted: §3b rewritten |
| O5 | Med | mpv public PiP larger than presented | D9: own M2b item, may slip to M4 |
| O6 | Med | Player window restoration reopens dead session | D10: restore main window only |
| O7 | Low | Shared bundle ID vs "Designed for iPad" availability | Accepted: ASC check in portal step (binary already `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO`) |
| O8 | Low | 4 MediaPlayerManager files use UIImage | Accepted: `PlatformImage` (M0) |

### Architecture
Design-twice: **(A)** Mac target compiles `Shared/` with membership exceptions + 2 shims (picked) vs **(B)** extract a CouchfinKit package for models/services/player core first. B hides more behind a boundary and would make UIKit leaks fail the package build, but it moves hundreds of upstream files and makes upstream merges painful; Phase 1 already brings CouchfinKit for new code. Red flags: #8 hand-synced list (A1, D4 shortcut); #6 two ways to nest folders (Q2, fixed by one tree case); none else.

```
Mac launch ─► ConnectToServer (sandbox UDP discovery) ─► SignIn (Keychain) ─► NavigationSplitView
                                                                             │ sidebar: Home / libraries / On This Device / Search
item ─► NavigationInjectionView(macOS branch) ─► openWindow(player) ─► MediaSession/MediaPlayerManager
                                                                         ├─ mpv (.sampleBuffer) ─► public PiP (M2b)
                                                                         └─ AVPlayer ─► AVPlayerView (PiP built in)
Bookmark state: resolve ─► ok ─► scan (background) ─► listed
                        ├─► stale ─► refresh bookmark ─► ok
                        └─► fails ─► unavailable (Locate… / Remove) ─► volume returns ─► ok
```

### Failure modes
| Path | Realistic failure | Handling | User sees |
|---|---|---|---|
| Discovery | sandbox blocks broadcast replies | M0 manual test; manual URL entry still works | "no servers found", can type URL |
| Player window | relaunch reopens with no session | D10 restoration disabled | nothing reopens |
| mpv PiP | macOS crops/blanks sample-buffer PiP | M2b QA; may slip (D9) | PiP button hidden if unsupported |
| Bookmarks | drive unplugged / folder moved | D5 + unit tests | dimmed "unavailable" + Locate… |
| Scan | huge/slow drive | D7 background scan | progress, window responsive |
| Open With | no sibling access | D8 offer | prompt to allow folder |
Critical gaps: 0.

### NOT in scope
- Chromecast, mini-player bar, photo crop/upload, iPhone Duo/tabletop, haptics, admin dashboard on Mac: iOS-only packages or features; revisit after v1.
- Per-commit 3-platform build check: declined in D4 (milestone builds only).
- CouchfinKit extraction: Phase 1.

### What already exists
- Engine `PlatformViewRepresentable` aliases (reused, D2). `MediaPlayerManager` + `MediaPlaybackPreferences` (English-first audio, resume) reused as-is. MPVUI AppKit video surface reused. `LocalMediaLibrary`/`LocalEpisodeQueue`/`LocalFolders` moved and reused. iOS `MPVSampleBufferPictureInPictureController` is the pattern for Mac mpv PiP.

### Worktree parallelization
| Step | Modules touched | Depends on |
|---|---|---|
| M0 skeleton | pbxproj, Shared/Couchfin/Platform, Shared/Components, Shared/Coordinators, Couchfin macOS/ | — |
| M1 browse | Couchfin macOS/Shell, Shared/Views | M0 |
| M2 player | Couchfin macOS/Player, Shared/Coordinators | M1 |
| M2b mpv PiP | Vendor/MPVUI | M0 |
| M3 device files | Shared/Couchfin/LocalFiles, Swiftfin/Couchfin/LocalFiles, Couchfin macOS/LocalFiles | M1 |
Lanes after M1: A: M2 (Player) · B: M3 (LocalFiles) · C: M2b (Vendor/MPVUI, can start after M0). Conflict flags: pbxproj exception lists (A, B), `LocalEpisodeQueue` autoplay (A, B): merge B before A's autoplay work. 3 lanes, 3 parallel / 2 sequential (M0, M1).

## Implementation Tasks
- [ ] **T1 (P1, human: ~1d / CC: ~30min)** — Navigation — macOS branch in `NavigationInjectionView`; player routes → `openWindow`
  - Surfaced by: Outside voice O1 · Files: `Shared/Coordinators/Navigation/NavigationInjectionView.swift`, `NavigationRoute+Media.swift` · Verify: Mac build; opening an item opens a player window
- [ ] **T2 (P1, human: ~1d / CC: ~30min)** — Platform — `Platform.swift` + `PlatformApp.swift`; AppKit bodies/exclusions for 7 Engine-alias files; UIImage → `PlatformImage` in 4 MediaPlayerManager files
  - Surfaced by: F2/O2/O8 · Verify: iOS, tvOS, macOS builds clean
- [ ] **T3 (P1, human: ~3d / CC: ~2h)** — MPVUI — drop `_MPVUIPictureInPicture` from macOS; public sample-buffer PiP on macOS; record in `COUCHFIN-PATCHES.md`
  - Surfaced by: F1 (D3, D9) · Verify: `nm`/strings on Mac binary show no `PIP.framework`; PiP manual QA
- [ ] **T4 (P2, human: ~2h / CC: ~10min)** — Sandbox — verify UDP discovery under App Sandbox
  - Surfaced by: A2 · Verify: Mac M0 QA finds LAN server
- [ ] **T5 (P2, human: ~2d / CC: ~1h)** — LocalFiles — move to Shared (tvOS excluded), generalized `LocalFolderID` tree, `.withSecurityScope` bookmarks with per-folder access, background scan, unavailable state
  - Surfaced by: Q1/Q2/Q3/P1/P2/A3 (D5, D7) · Verify: unit tests (T6) + iPhone On This Device smoke
- [ ] **T6 (P2, human: ~1d / CC: ~30min)** — Tests — Mac Swift Testing target: folder tree (iPhone regression), `LocalEpisodeName`, bookmark states
  - Surfaced by: Test review (D6) · Verify: `xcodebuild test` on Mac scheme green
- [ ] **T7 (P2, human: ~1d / CC: ~30min)** — Open With — play file, offer folder access via preset open panel, bookmark on allow
  - Surfaced by: O3 (D8) · Verify: Open With → allow → next episode autoplays
- [ ] **T8 (P3, human: ~1h / CC: ~5min)** — Scenes — player `WindowGroup` restoration disabled; main window restores
  - Surfaced by: O6 (D10) · Verify: quit mid-video, relaunch: only browse window
_No new tasks from Performance beyond T5._

### Completion summary
- Step 0: Scope Challenge — scope accepted as-is
- Reality rows: 7/7 applicable rows emitted (`PLAN_REALITY` complete), 0 unverified premises
- Architecture Review: 3 issues found
- Code Quality Review: 3 issues found
- Test Review: diagram produced, 19 gaps identified
- Performance Review: 2 issues found
- NOT in scope: written
- What already exists: written
- TODOS.md updates: 0 items proposed to user (D4 upgrade trigger lives in the decision log)
- Failure modes: 0 critical gaps flagged
- Unresolved decisions: 0 in this review
- Outside voice: codex unavailable (workspace out of credits); native Claude Plan fallback completed, 8 findings
- Parallelization: 3 lanes, 3 parallel / 2 sequential
- Lake Score: 5/9

## GSTACK REVIEW REPORT
| Review | Trigger | Why | Runs | Status | Findings |
|--------|---------|-----|------|--------|----------|
| CEO Review | `/plan-ceo-review` | Scope & strategy | 0 | — | — |
| Outside Review | codex (unavailable: out of credits) → native Claude Plan fallback | Independent 2nd opinion | 1 | unavailable (native completed) | 8 findings, all resolved |
| Eng Review | `/plan-eng-review` | Architecture & tests (required) | 1 | ISSUES OPEN | 27 issues, 0 critical gaps (all dispositioned; mapped to T1–T8) |
| Design Review | `/plan-design-review` | UI/UX gaps | 0 | — | — |
| DX Review | `/plan-devex-review` | Developer experience gaps | 0 | — | — |

**OUTSIDE COVERAGE:** codex, plan-review phase: unavailable (workspace out of credits). Native Claude Plan subagent completed within the 5-minute window: 8 findings (3 High, 3 Med, 2 Low), all resolved via D8–D10 or accepted as routine.
**VERDICT:** No review CLEAR; findings are mapped work, not blockers. Eng review complete with issues open (T1–T8). eng review required
NO UNRESOLVED DECISIONS
