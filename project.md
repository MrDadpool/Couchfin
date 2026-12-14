# Couchfin

Identity: DadMadeAnApp / `com.dadmadeanapp.couchfin` / support@dadmadeanapp.com / privacy@dadmadeanapp.com

Waiting on: none
Next action: David: install a Plex server (or point Couchfin at one) so Claude can test Plex sign-in, home, play and download; meanwhile Claude plans the anime/TV tracking feature (iCloud, TVmaze + AniList).

## Goal
Personal fork of Swiftfin (Jellyfin client, iOS + tvOS) for family devices: rebrand plus offline downloads, auto-download, system controls and tvOS Top Shelf.
Done = v1 phases 0 to 4 built, tested on family devices via TestFlight internal.

## Monetization
- [x] Free (personal/family only, TestFlight internal, no App Store release)

## iPhone Duo status (required, see `iphone-duo.md`)
- [x] Built with iOS 27.1+ SDK (iphoneos27.2, Xcode 27.2, 2026-12-02)
- [ ] `app-resizability` skill run, findings fixed (upstream issues noted in PLAN.md §1; new Couchfin screens only)
- [ ] `iphone-duo.md` checklist walked
- [ ] Tested on iPhone Duo sim: closed / open / partially folded / rotated (note any untested pose)
  - 2026-12-09 real Duo, tested by David: Split View with Couchfin on left and right, divider narrow and wide, half-folded, inner display upside down; browse, item pages, downloaded-movie playback with subtitles all OK.
  - 2026-12-02 sim `iPhone Duo Couchfin` (DCDBC9E3-55F1-439A-AE70-665F8CB16426), sign-in screen only (no server on sim): closed OK (vertical side bar, gear present); DeviceHub pose 2 (hinge drawn bent, likely partially folded) OK; pose 3 (flat open landscape) OK; rotated (inner portrait, horizontal hinge) OK. Pose labels could not be read from DeviceHub. Sign-in and library flows not tested.
  - Upstream issue (not fixed): with no server added, regular-width layout shows no Settings/Advanced gear (`SelectUserView.swift:338` adds it only when `viewLayout.isCompact`; large layout puts it in the user-list bottom toolbar, which `ConnectToJellyfinView` replaces). Same on iPad.
- [ ] Duo screenshots captured: not needed (no App Store release)

Upstream status: partly Duo-ready (upstream ships a Duo screenshot script). Known: iPhone-idiom portrait lock in `RootView.swift:44`, `UIScreen.main` in `NotchReader.swift:98`. Migration of upstream code offered as a separate task.

## In progress
- Plex (full app mode), resumed 2026-12-14. Core committed (53f71850). P1 app wiring steps 1-8 built 2026-12-14 (connect falls back to Plex incl. port 32400, plex.tv/link sign-in text, no websocket/segments, mpv + direct file URL, downloads; 3 platforms build), not committed. Not tried on a real Plex server: needs one installed.

- Phase 0 rebrand committed on branch `phase-0-rebrand` (23010e88, 2026-12-02, not pushed). Only the tvOS archive is left.

### Resume here (Phase 0)
Done (committed 23010e88 on `phase-0-rebrand`):
- Bundle ID, product/target/scheme names, versions 1.0 (1), single iOS icon, Info.plists, URL scheme, CouchfinIdentity, DeviceType, DeepLink, Spotlight, About links, all-locale strings (see `Documentation/couchfin-rebrand-inventory.md`)
- 2026-12-02: ran `Tools/Couchfin/render_branding.py` (iOS `.icon`, `couchfin-logo` imageset + Contents.json, tvOS brandassets PNGs); logo swaps to `.couchfinLogo`; About shows "Couchfin" + "Based on Swiftfin" row; App Icon picker hidden; `Strings.swift` regenerated; Fastfile bundle/scheme/target names; CI schemes renamed; `testflight.yml` gated to `jellyfin/Swiftfin`; `NOTICE.md`, README fork section, `Resources/CouchfinBranding/README.md`, `Documentation/couchfin-testflight.md`, `Documentation/couchfin-rebrand-inventory.md`

Built 2026-12-02: iOS + tvOS sim Debug pass; iOS Release archive OK (com.dadmadeanapp.couchfin 1.0 (1), team 27SFL85FT2). Macros trusted in Xcode; SwiftFormat + SwiftLint installed via Brewfile. Build log has repeated "Internal Error: DecodingError.dataCorrupted ... Corrupted JSON" lines from Xcode's package compile jobs; non-fatal, not from our scripts.

Blocked:
- tvOS Release archive: "No profiles for 'com.dadmadeanapp.couchfin' were found ... tvOS App Development provisioning profiles". Needs a profile created via Xcode signing (account action, David only).

Remaining, in order:
1. David (at home): pair the Apple TV so Xcode can register it. Cause: no Apple TV registered to team 27SFL85FT2, and a development profile needs a registered device. Steps: Apple TV Settings → Remotes and Devices → Remote App and Devices; Device Hub → select Apple TV → Pair, enter code; Xcode: `Couchfin tvOS` scheme + Apple TV destination → ⌘B (automatic signing registers it and makes the tvOS profile). Apple TV needs tvOS 26.1+. Then Claude checks the profile exists and re-runs the tvOS archive
2. Push `phase-0-rebrand` / merge to main when David says
3. David checks server dashboard shows "Couchfin" after signing in from the sim or a device

## Next up
- Phase 0: repo setup and rebrand
- Phase 1: offline downloads (iOS), with English-first audio and resume to the second (PLAN.md §4)
- Phase 1b: device files: BUILT 2026-12-04, sidecar subtitles 2026-12-11 (see Completed). Left: device test of a file picked in the Files app (bookmark path is built), iOS Add Folder on a device (iCloud Drive folder), sidecar subtitles over WebDAV on a real share, Duo open/folded poses
- Phase 2: auto-download next episodes (iOS)
- Phase 5 (after Phase 1): other sources (PLAN.md §7b). Emby and WebDAV shares done 2026-12-10. DLNA/UPnP dropped 2026-12-11. Plex next after Phase 1b leftovers (plan review first; no Plex server yet)
- After Plex: anime/TV tracking (decided 2026-12-14, see Decisions). Lists (watching, completed, want to watch), where you are in each series, discovery search, air-date calendar, notify on release, notify when the episode is on your server then auto-download. iCloud is the store; optional sync to AniList, Trakt, Simkl. Show data: TVmaze (TV) + AniList (anime). Needs a plan, plus an iCloud container (David adds the iCloud capability in Xcode signing)
- LAST, Apple TV block (on hold 2026-12-14): all 4 Apple TVs are Apple TV HD on tvOS 26.6.1 (no tvOS 27). Pairing succeeds but Xcode 27.2 never connects (TV never advertises `_remotepairing._tcp`; tunnel requests fail). Paths: TestFlight install, or a tvOS 27 Apple TV 4K. The tvOS profile still needs a registered device: pair the Apple TV with Xcode, tvOS archive/profile, Phase 3 tvOS checks, Phase 4 Top Shelf extension

## Completed
- 2026-12-14: Plex in the app, tested on the Duo against OTHERLAND's Plex (10.130.176.202:32400): add server, sign in, Home, item pages, playback, downloads (original file). Season download sheet picks single episodes. Server address check re-runs only on network change. Library tiles on Plex: issue dropped by David
- 2026-12-14 (not committed, not tested): Remove from Next Up. Long-press an episode in the Home Next Up row → "Remove from Next Up". Jellyfin/Emby have no API for it, so hidden episode IDs are kept per user on the device (`NextUpHiddenItems`, `hiddenNextUpItemIDs`, max 500); the row drops it at once; the show comes back when its next episode changes. No un-hide screen yet. iOS/tvOS/macOS build pass. OTHERLAND Jellyfin+Emby ports were down at 1:26 pm (machine up, RDP/SMB open), so nothing server-side tested
- 2026-12-14 (not committed, needs Duo test by David): (1) Marked played when stopped with 5 min or less left (and at least half watched): streams (`MediaProgressReporter`, works for Emby too), downloads, device files. (2) Opens to the last server: a background refresh launch restored the session before the database opened, failed and wiped the saved user (Duo log 2026-12-13 15:54 and 21:23 "Unable to restore launch session"); background restore now opens the database first and never signs out (`startForBackgroundLaunch`). Duo's saved user is currently empty, so pick Jellyfin once. (3) Theme presets: grid replaced by a Preset menu; preset match compares resolved colors (Cinema showed "Custom"). (4) Audio hitch on cold launch (both Duo cases were the first playback after launch, fixed by relaunch): rebuild mpv audio output 2 s into the first playback of each launch, and after AirPods/route changes; route changes now logged. iOS/tvOS/macOS builds pass. Sim: Preset menu seen in closed pose only; Custom→Cinema fix not sim-checked
- 2026-12-11: Sidecar subtitles for device files, added folders (Mac) and WebDAV shares: `Movie.srt`, `Movie.en.srt`, `Movie.eng.forced.srt`, `Movie.English.SDH.ass`, `Movie.pt-BR.default.vtt`; any subtitle in a single-video folder. Matcher in CouchfinKit (`SidecarSubtitles`, 6 tests, 53/53 pass); tracks load only when picked; share subtitles only from the video's own folder, with its sign-in. CouchfinKit now linked into the Mac target. iOS, macOS, tvOS builds pass. Sim-tested on the Duo (closed only): forced English sidecar auto-picked under English audio, SDH and Japanese listed and SDH shown when picked, E02 gets none of E01's files. Not tested: WebDAV sidecars, Mac. Limit: a single file picked in the Files app has no access to its folder, so its sidecars are not found; Add Folder (now on iPhone too, + menu and empty screen; swipe or long-press to remove) covers that. Review fixes: folder listed off the main thread, title words not read as languages (`It.mkv`), macOS `._` files ignored (also hidden from share listings), `Movie.mkv` no longer takes `Movie.Part2.*.srt`. 56/56 CouchfinKit tests. iOS Add Folder not sim-tested (Mac screen locked)
- 2026-12-10: WebDAV network shares (`Couchfin/Couchfin/Shares/`): Add Share (On This Device → +), browse folders, stream through the device-file player (resume, watched, next episode, English-first via MKV range reads), password in Keychain, HTTPS→HTTP fallback. Tested on the Duo against a local Apache WebDAV share: E01 played, marked watched, E02 autoplayed. Not checked in every Duo pose
- 2026-12-10: Emby follow-ups: no Quick Connect/splash/media-segment requests, websocket at /embywebsocket with text keep-alives (stays connected); audio/video recovery after background (AirPods resume, slow-motion HEVC); Mark as played + Mark as unplayed side by side; vendored SDK deprecation warnings 69→0
- 2026-12-10: Phase 3 Now Playing (iPhone/iPad) tested on the Duo: lock screen, Control Center, AirPods, downloads artwork offline (saved image), long-form video route policy, stop clears Now Playing. tvOS checks are in the Apple TV block
- 2026-12-10: Phase 2 auto-download, Volume Boost (+6 dB default), server address failover (home/Tailscale) tested on the Duo and pushed
- 2026-12-01: Mapped upstream Swiftfin architecture, wrote PLAN.md
- 2026-12-04: Phase 1b device files built (`Swiftfin/Couchfin/LocalFiles/`): On This Device tab + signed-out button, Add Files picker, Documents folder scan, "Open in Couchfin", MKV/MP4 track reader, English-first audio, resume every 5 s + pause/seek/background, watched rule (90% or last 2 min of 10+ min), player runs without a server session. Sim-tested signed out on iPhone Duo (closed): English picked over Japanese default (MKV + MP4), commentary skipped, resume, switch file while playing, watched marking, list UI. Not committed
- 2026-12-04: Streaming audio prefers Jellyfin Preferred Language → device languages (English) over file default; ISO 639-2/B codes mapped; position reported immediately on pause/seek/backgrounding. iOS + tvOS sim build pass, not device-tested, not committed
- 2026-12-04: Tabletop (half-folded Duo) reflection: image-based (stills ~4/s), never touches the live video layer (the first replicator version blanked video on device and was reverted). Needs vendored MPVUI (`Vendor/MPVUI`, patch notes in `COUCHFIN-PATCHES.md`). "Tabletop reflection" on/off setting (Video Player + Advanced). Sim-tested; not device-tested; not committed
- 2026-12-04: Settings tab on iOS (5th tab); SettingsView hides its close button as a tab; signed-out On This Device has a Settings button (app settings)
- 2026-12-04: iOS deployment target 27.0. Async audio session activate/deactivate (fixes Xcode "AVAudioSession Hang Risk"), interruption handling moved to iOS 27 notifications (tvOS keeps old), all new iOS 27 deprecation warnings in project code fixed. iOS + tvOS build clean
- 2026-12-04: Device-file next-episode autoplay: `LocalEpisodeQueue` matches episodes by file name (S01E02, 1x02, Ep 2, "Show - 02"); own "Auto play device files" setting (default on); in-player autoplay/next/previous buttons work. Sim-tested E01 → E02. Not committed
- 2026-12-09: Fixed player controls never auto-hiding: activity observer ignored buffering -> nil (upstream bug, `VideoPlayer+ViewState.swift:527`). Verified on real Duo (open). Commit 89b54001

## Decisions (log choices only David can make, with date)
- 2026-12-14: Anime/TV tracking: iCloud is the main store; optional sync with AniList, Trakt and Simkl. Show info and air dates from TVmaze + AniList. New episodes: air-date calendar, notify on release, notify when on your server (then auto-download). Plex goes first
- 2026-12-14: Apple TV work on hold
- 2026-12-11: Plex works like Jellyfin and Emby: full Couchfin UI (home, posters, item pages) on a Plex server, not a share-style browser
- 2026-12-11: Plex: build it (DLNA/UPnP dropped). No Plex server yet; David installs one later, build against the API docs until then. Phase 1b leftovers go first, then Plex plan review
- 2026-12-10: Phase 5 home sources: Emby server; network shares over WebDAV only (no SMB)
- 2026-12-10: WebDAV addresses without a scheme keep the silent HTTPS→HTTP fallback, password included (home NAS boxes often serve plain HTTP); no warning or block
- 2026-12-10: All Apple TV work (pairing, tvOS archive, tvOS Now Playing checks, Top Shelf) moves to the very end
- 2026-12-09: Player controls auto-hide stays at upstream timing (iOS 5 s; tvOS 10 s, 2 s progress-only)
- 2026-12-01: Distribution = personal/family only, Xcode installs + TestFlight internal
- 2026-12-01: Bundle prefix com.dadmadeanapp.couchfin, URL scheme couchfin://, App Group group.com.dadmadeanapp.couchfin
- 2026-12-01: Fork at MrDadpool/Couchfin (created; repo-local git credential helper pushes as MrDadpool)
- 2026-12-01: Versions start 1.0 (1); product/target/scheme names = Couchfin (folders, xcodeproj and Swift type names stay Swiftfin for clean rebases); Downloads tab approved; transcode presets 8/4/1.5 Mbps
- 2026-12-01: Single Couchfin app icon, no alternate icon picker (Claude's call, David deferred)
- 2026-12-04: Audio default = Jellyfin Preferred Language, then device languages, then server default
- 2026-12-04: Local files = both Couchfin downloads and any device file; "On This Device" tab (Downloads + Files); device files play signed out
- 2026-12-04: Tabletop reflection must be clearly visible; vendor MPVUI (not fork) to get video frames; on/off setting to save battery
- 2026-12-04: Settings reachable everywhere via a Settings tab
- 2026-12-04: iOS deployment target raised to iOS 27
- 2026-12-04: Support Emby, Plex, network shares and DLNA/UPnP besides Jellyfin; after Phase 1 downloads; tested at David's home, not at work
- 2026-12-04: Native macOS SwiftUI app (PLAN.md §3b), built before Phase 1 downloads; Mac App Store channel (sandboxed), shared bundle ID com.dadmadeanapp.couchfin (universal purchase), macOS 27 minimum; eng review before M0

## Cinema design pass (2026-12-04)
- Replaced placeholder couch branding with an amber cinema-seat/play mark; regenerated iOS, in-app, tvOS and Top Shelf assets from the existing SVG pipeline.
- Default appearance is dark with an adaptive amber accent. Saved user appearance/accent preferences still win.
- Replaced the signed-out connection prompt with a compact library chooser. Removed duplicate branding/local-file entry points and restored the Settings menu when no server exists at regular width.
- Added an artwork spotlight to the existing recently-added home group, with shared paging, context menus and existing detail routing. Stronger shelf headings and spacing; local rows use clearer titles and charcoal surfaces.
- Server-connected Home/search/detail runtime verification is deferred at David's direction because no test server is reachable. No upstream PR or commit created.
- Duo remains partly ready: launch screen visually checked on inner display; existing portrait lock and unverified closed/half-folded/rotation/multitasking states remain. This pass is not a full Duo migration.

Verification limits for this pass:
- Launch screenshots checked on Duo inner display and iPhone Air, plus Accessibility XXXL launch rendering. Default text size restored by relaunching without the temporary launch argument.
- UI automation returned successful taps without navigation or opening the existing Settings menu on both simulators. Local browsing, import, Settings and playback interaction checks are not claimed as passed.
- tvOS simulator builds (generic and arm64) failed in existing external macro implementation loading with malformed plugin responses and consequent generated-member errors. Shared color availability was checked against the tvOS SDK and guarded appropriately.
- Final iOS build and run passed after all code edits (XcodeBuildMCP, 58.8 s). Verification ledger: 3 met, 2 unmet; no abandoned gates. Unmet gates cover runtime local navigation/playback and the complete visual matrix.

### Launch revision after visual feedback (2026-12-04)
Replaced the sparse library chooser with original cinematic montage artwork, a viewport-height composition, bottom-aligned invitation and clear server/local playback actions. Artwork is decorative and does not claim titles exist in the user's library. Existing navigation routes are reused. iOS build/run passed (50.1 seconds). This supersedes the earlier launch screenshot and chooser design.
