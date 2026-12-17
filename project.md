# Couchfin

Identity: DadMadeAnApp / `com.dadmadeanapp.couchfin` / support@dadmadeanapp.com / privacy@dadmadeanapp.com

Waiting on: you to pick the new app name (Jellyfin discourages "-fin" names)
Next action: Choose the new app name; then privacy policy page, rename and the rest of submit-checklist.md

## Resume here (2026-12-15)
2026-12-17: `lgpl-player` merged into `main` (fast-forward) and both pushed to MrDadpool/Couchfin. David checked Open Source Licenses on the Duo in all poses (closed, open, half folded): OK.
Branch history below kept for reference.

On `lgpl-player` (App Store prep):
- a83989cc Plex removed. 7861b93d rebrand leftovers. fb965054 LGPL player library. a9110a82 swipe-to-delete servers (Settings → Servers). 4670cff2 three dead helpers removed. bbb52f94 Tracking is TVmaze only (AniList removed, credit links).
- Tested on the Duo by David: video plays with the LGPL library; swipe-delete removed the old Plex server.
- Not tested: Tracking search/add after the AniList removal; "Data from TVmaze" links; "No longer updated" note on old AniList shows; Duo poses for these.
- Apple TV target does not link (the LGPL library has no tvOS slices yet). Apple TV is built LAST (David, 2026-12-15).

Player library: `~/Developer/MPVUI-build`, branch `lgpl` (55126d8, pushed to DadMadeAnApp/MPVUI). Release 0.11.0-lgpl.1 (iOS, iOS sim, macOS). Rebuild: `cd ~/Developer/MPVUI-build && set -o pipefail && just build -- --slices ios,isimulator,macos --arch arm64` (~8 min). tvOS later: `--slices tvos,tvsimulator,macos`, then `just release`.

Open decisions (David):
1. DECIDED 2026-12-17: accept LGPL v3 for the player library (MPVUI's AVFoundation patches from Plezy and the MoltenVK patch are LGPL-3.0). Licenses screen must cover LGPL v3 terms. Details under "GPL fix" below.
2. New app name (later; Jellyfin discourages "-fin" names).
3. Optional: email AniList (contact@anilist.co) or Kitsu (legal@kitsu.app) for written permission if anime coverage on TVmaze is not enough.
4. Done 2026-12-17: `lgpl-player` merged into main and pushed.

Next steps (in order):
1. Done 2026-12-17: David tested Tracking on the Duo (search, add, open, TVmaze link): all worked.
2. Done 2026-12-17 (not yet on device): Open Source Licenses screen, About → Open Source Licenses. Player notice (LGPL v3), links to the player library source (DadMadeAnApp/MPVUI tag 0.11.0-lgpl.1), Couchfin source and `Documentation/couchfin-player-source.md` (rebuild + relink steps); 19 player parts, LGPL-3.0 / GPL-3.0 / LGPL-2.1 full texts, 38 Swift packages. Data: `Shared/Resources/Licenses.json`, made by `python3 Tools/Couchfin/generate_licenses.py` (rerun after package or player library changes; player texts in `Tools/Couchfin/Licenses/player/`, checked against each project's license file). Also fixed upstream "MLP 2.0" label to "MPL 2.0". Duo sim: closed pose (list + text page) and flat open checked; book fold showed the text page blank, fixed by removing `avoidingFold()` (the sheet moves itself), fix not re-checked on the sim because another session was using DeviceHub. The rebuild guide link points at main: it 404s until lgpl-player is merged.
3. Rename, then App Store prep (`/Users/davidmartinez/GitHub/app-template/submit-checklist.md`).
4. Last: Apple TV (tvOS library slices, tvOS target, device pairing).

## Goal
Personal fork of Swiftfin (Jellyfin client, iOS + tvOS) for family devices: rebrand plus offline downloads, auto-download, system controls and tvOS Top Shelf.
Done = v1 phases 0 to 4 built, tested on family devices via TestFlight internal.

## Monetization
- [x] Free (personal/family only, TestFlight internal, no App Store release)
- [ ] Exploring (2026-12-14): paid App Store release (small upfront fee). Not decided. Blockers in "App Store readiness" below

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
- Anime/TV tracking (PLAN.md §7d), T1 built 2026-12-14, committed c5639a28 (2026-12-15): Tracking tab (iPhone + Mac) with Upcoming / Watching / Want to Watch, Completed + Dropped lists; search TVmaze and add (AniList removed 2026-12-15, see Decisions); show page with list, season/episode progress, next episode, notify-when-it-airs toggle; local release notifications; SwiftData store set for CloudKit (stays on device until the iCloud capability is added). 3 platforms build, lint clean. Tab bar checked on the Duo (closed + open landscape); Tracking screens not yet tried. Next: T2 iCloud capability (David), T3 server link + on-server notify + auto-download, T4 sync only with a source that permits it.

- Plex: removed 2026-12-15 on branch `lgpl-player` (App Store: Plex terms block it). Bridge package, app wiring, Plex downloads and the plex.tv/link string are gone; code stays in git history (53f71850, 2a664f5c, dd97243f). A Plex server saved on a device now shows as unreachable; remove it in Settings → Servers (swipe left, Delete).

- Phase 0 rebrand in main (branch `phase-0-rebrand` fully merged; reviewed 2026-12-15). Only the tvOS archive is left (Apple TV on hold).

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

## App Store prep (2026-12-17, name-independent part)
- `submit-checklist.md`, `metadata-worksheet.md`, `iphone-duo.md` copied in from app-template; section 2 ticked with evidence.
- Privacy manifest fixed: DiskSpace 85F4.1 added (was missing: ITMS-91053 risk), FileTimestamp DDA9.1 added; unused disk-space helper removed. Mac copyright set to "© 2026 DadMadeAnApp".
- Duo audit (static): no high findings. Fixed: toolbar Delete / Select All / Cancel buttons now have title + symbol (can go vertical), deprecated toolbar placements in DevicesView, dead pre-iOS-26 close button branch.
- Left as is (upstream, tested OK on the Duo by David): custom bottom bar on SelectUserView at regular width; global `UINavigationController.viewWillLayoutSubviews` override (no super call) in CouchfinApp.swift; `UIDevice.isPad` status-bar check in VideoPlayer.swift; `UIRequiredDeviceCapabilities = armv7`; `UIApplicationSupportsMultipleScenes = false`.
- Waits on the name: privacy policy page (dadmadeanapp.com/<app>/privacy/), metadata, screenshots, ASC record.
- App Privacy answers must cover Google Cast SDK's declared data (device ID, diagnostics, product interaction; not linked, no tracking) and location use for the Wi-Fi name.

## App Store readiness (2026-12-14)
License check before any App Store release. Free or paid makes no difference: all three block either way.

Blockers:
1. GPL video player (mostly fixed 2026-12-15: Couchfin now uses the LGPL build; open: LGPL-3.0 patches, see below). `Vendor/MPVUI/Package.swift` pulls the binary `Libmpv-GPL` (mpv `-Dgpl=true`, FFmpeg `--enable-gpl`, plus Samba `libsmbclient`, GPLv3). FSF: App Store terms conflict with every GPL version.
2. Name "Couchfin". Jellyfin's branding page (jellyfin.org/docs/general/contributing/branding) discourages "[word]fin" names and asks for a unique name; "a Jellyfin client" in the subtitle/description is fine. Apple 5.2.1 (trademarks). Rename before submitting.
3. Plex. Resolved 2026-12-15: Plex support dropped. (Apple 5.2.2 needs permission under Plex's terms of use.) plex.tv blocks automated fetches: David reads https://www.plex.tv/about/privacy-legal/plex-terms-of-service/, or ship without Plex.

Not blockers: MPL-2.0 allows selling (publish source of MPL files + say where in the app); GoogleCast Apache 2.0, MPVUI code MIT, jellyfin-sdk MPL. Apple 4.3(b) copycat risk is low (downloads, Emby, WebDAV, Plex set it apart). Apple guideline quotes came from a page summary: re-check exact wording before submitting.

### GPL fix: LGPL libmpv rebuild
What is lost (checked in FFmpeg LICENSE.md + configure, mpv Copyright + meson.build, Couchfin + MPVUI code): no user-facing feature.
- SMB playback in the player (unused; Couchfin uses WebDAV)
- FFmpeg GPL filters (unused; MPVUI deinterlace uses bwdif/yadif/idet, all LGPL)
- FFmpeg GPL x86 speed-ups (Intel Mac and simulator only)
- mpv GPL-only parts: X11, OSS, vdpau, JACK, DVD, CDDA, DVB, caca, Direct3D (not on Apple, not in this build)
- Encrypted RTMP (RTMPE, needs GMP; unused)
Required swap: FFmpeg TLS GnuTLS (needs Nettle + GMP, LGPLv3/GPLv2 only) to Apple Secure Transport (decided 2026-12-15). OpenSSL was tried first: OpenSSL 3 is Apache-2.0, and FFmpeg's LICENSE.md says Apache-2.0 libraries need `--enable-version3`, so that build came out "LGPL version 3 or later". Secure Transport is a system library (TLS 1.0 to 1.2, Apple calls it legacy): an HTTPS server that only allows TLS 1.3 will not stream in the player. David's servers are all plain HTTP (Duo network log, 2026-12-15). Recipe now fails the build unless FFmpeg's config.h says "LGPL version 2.1 or later".
Libmpv is already a dynamic framework (LGPL relink rule OK). Remaining risk: LGPL on the App Store is low, not zero.

Done 2026-12-14:
- Forked LePips/MPVUI to https://github.com/DadMadeAnApp/MPVUI (public). Clone: `~/Developer/MPVUI-build` (moved 2026-12-15 from `Tools/MPVUI-build`: the build breaks on paths with spaces), branch `lgpl` from 0.11.0 (07a68c7, same as vendored copy). Not pushed.
- Recipe edits (16 files): mpv `-Dgpl=false`; FFmpeg no `--enable-gpl`, no SMB, gnutls+gmp to openssl; Inputs.lock.json `gpl: false`, dropped gmp/nettle/gnutls/libsmbclient; validator requires non-GPL; notices ship FFmpeg COPYING.LGPLv2.1 + mpv LICENSE.LGPL; binary renamed `Libmpv-LGPL`.
- `brew bundle` (MPVUI Brewfile) installed 21 tools (also reinstalled libtiff, webp); `brew install ninja` (1.13.2).
- Build attempts (stopped by David, left as is): `just setup` failed twice, `just build` failed once. `.build/` in the clone holds partial downloads.
- 2026-12-15: `just setup` passed; first `just build` (ios, isimulator, macos) passed but FFmpeg was LGPL v3 (OpenSSL + `--enable-version3` left from upstream). Fixed: dropped OpenSSL and `--enable-version3`, `--enable-securetransport`, license check after configure. Also restored 68 MPVUI Swift files that Couchfin's SwiftFormat had reformatted on 2026-12-14 (format only, no license edits).
- 2026-12-15: rebuild (ios, isimulator, macos) passed in 496 s. Checked: FFmpeg config.h "LGPL version 2.1 or later", CONFIG_GPL 0, CONFIG_VERSION3 0, CONFIG_SECURETRANSPORT 1, HTTPS/TLS protocols on; mpv `-Dgpl=false` (HAVE_GPL 0); binary links Security.framework, no OpenSSL strings; native checks complete. tvOS build started, then stopped: David wants Apple TV built last.
- 2026-12-15: pushed branch `lgpl` (55126d8) to DadMadeAnApp/MPVUI; published pre-release https://github.com/DadMadeAnApp/MPVUI/releases/tag/0.11.0-lgpl.1 (ios, ios-simulator, macos; checksum 593c2f64...fcc5, download verified). Couchfin `Vendor/MPVUI/Package.swift` points at it (target `Libmpv-LGPL`); Couchfin iPhone + Mac build. 2026-12-15: David played video on the Duo with the LGPL library: no issues. Settings → Servers swipe-to-delete removed the old Plex server on the Duo.
- 2026-12-15 OPEN ISSUE: the mpv side is not LGPL 2.1. MPVUI's `Build/Patches/AVFOUNDATION_CREDITS.md` says Plezy's changes in the AVFoundation patches (mpv 0005/0006/0007 and related) are LGPL-3.0 at the pinned MPVKit revision b8b922ec, and MPVKit's LICENSING.md lists cxfksword's MoltenVK patch as LGPL-3.0. So the library as shipped is LGPL v3 as a whole, whatever FFmpeg reports. Options: accept LGPL v3 (App Store risk: LGPL v3 section 4 relinking + installation information on an iPhone), or replace those patches with LGPL-2.1 code (vo=avfoundation is what MPVUI uses for PiP and the tabletop mirror: large job), or get legal advice. Needs David's decision.
- Security review (2026-12-15) on the TLS switch: Secure Transport has no TLS 1.3 (David accepted); certificate checking is unchanged from before (mpv `tls-verify` defaults to no, MPVUI passes it through), not a regression.

Build problems found (fix before the next build):
- Paths with spaces break MPVUI's pkg-config bootstrap (clang splits `1. Mobile Apps/2. Active Dev`). Fixed 2026-12-15: clone moved to `~/Developer/MPVUI-build`.
- Locked glslc was shaderc v2026.4; Homebrew has v2026.5-rc1. Fixed 2026-12-15: `tools.glslc` in `Build/Inputs.lock.json` set to the installed `glslc --version` output.
- ninja wheel path bug in `Bootstrap.swift` (expects `ninja/data/bin/ninja`, wheel has `ninja-1.13.2.data/scripts/ninja`). Worked around: Homebrew ninja 1.13.2 is found first.
- Chain build commands with `set -o pipefail` (a `| tail` hid setup's failure and build ran anyway).

Next (in order), updated 2026-12-15:
1. Done: build fixes, setup, iOS/sim/macOS build, FFmpeg "LGPL version 2.1 or later" checked
2. Done: `lgpl` pushed, release 0.11.0-lgpl.1 published
3. Done: Couchfin points at `Libmpv-LGPL` (fb965054); iOS + macOS build; Duo playback OK (David)
4. Done 2026-12-17: David accepted LGPL v3
5. Done 2026-12-17: wider Duo playback test by David (MKV, HEVC HDR/Dolby Vision, AV1, ASS subtitles, HTTPS, WebDAV, downloads, device files): all worked as far as he could tell
6. Done 2026-12-17: Open Source Licenses screen; Couchfin repo is already public
7. Rename (blocker 2)
8. Last: tvOS slices (`--slices tvos,tvsimulator,macos`), `just release`, new release with all slices, Couchfin tvOS build

## Next up
- Phase 0: repo setup and rebrand
- Phase 1: offline downloads (iOS), with English-first audio and resume to the second (PLAN.md §4)
- Phase 1b: device files: BUILT 2026-12-04, sidecar subtitles 2026-12-11 (see Completed). Left: device test of a file picked in the Files app (bookmark path is built), iOS Add Folder on a device (iCloud Drive folder), sidecar subtitles over WebDAV on a real share, Duo open/folded poses
- Phase 2: auto-download next episodes (iOS)
- Phase 5 (after Phase 1): other sources (PLAN.md §7b). Emby and WebDAV shares done 2026-12-10. DLNA/UPnP dropped 2026-12-11. Plex next after Phase 1b leftovers (plan review first; no Plex server yet)
- After Plex: anime/TV tracking (decided 2026-12-14, see Decisions). Lists (watching, completed, want to watch), where you are in each series, discovery search, air-date calendar, notify on release, notify when the episode is on your server then auto-download. iCloud is the store. Show data: TVmaze only (AniList removed 2026-12-15: its terms ban trackers). Needs a plan, plus an iCloud container (David adds the iCloud capability in Xcode signing)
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

- 2026-12-15 RESOLVED (Tracking data sources, checked at primary sources): David chose TVmaze only; AniList code removed (bbb52f94).
  - AniList API terms (docs.anilist.co/guide/terms-of-use): "Use of the AniList API within competing, non-complementary services of the same nature is prohibited. This includes, but is not limited to, anime and manga list or tracker services." Couchfin's Tracking tab is an anime tracker list. Also: free under $150/month revenue, commercial license above that (contact@anilist.co). Needs David's call: ask AniList, drop AniList (TVmaze covers many anime), or another source.
  - Anime source alternatives checked 2026-12-15: MAL API (commercial needs MAL's written OK), TMDB (paid commercial agreement), AnimeSchedule.net (written OK for commercial), TheTVDB (paid license). Kitsu: public reads with no key, nextRelease filled for some airing shows (checked live), but its terms (kitsu.app/terms) are behind Cloudflare: curl, headless browser, archive and source all failed. David pasted them 2026-12-15 (v1.0, Dec 1 2016): §1.3 "You may not, under any circumstances, make commercial use of ... Kitsu content ... separate or apart from your use of Kitsu Services"; without prior written consent you may not "(b) sell, distribute or otherwise make available the Kitsu Services or components thereof"; §4 "To the extent Kitsu permits the use of Kitsu's API, such use will be subject to a separate set of terms available upon request"; §1.5/§2.3 Kitsu name and logo need written permission. Contact legal@kitsu.app. Verdict: no better than AniList for a paid app; only TVmaze is free for commercial use. Jikan, AniDB, Simkl, Shikimori, Trakt not checked (blocked).
  - TVmaze API is CC BY-SA: credit TVmaze with a link inside the app. Added 2026-12-15 ("Data from TVmaze" link in search, TVmaze page link on the show screen; committed bbb52f94).

## Decisions (log choices only David can make, with date)
- 2026-12-15: Tracking uses TVmaze only. AniList code removed (terms ban tracker apps); shows already added from AniList keep list and progress, show "No longer updated", never refresh or notify. Add another anime catalog only with its written permission.
- 2026-12-15: Apple TV is the last thing built (player library tvOS slices included). Until then Couchfin's tvOS target will not build once it uses the LGPL library.
- 2026-12-15: App Store prep: drop Plex support (Plex terms block it). New app name decided later. Start the LGPL player rebuild now, on a new branch.
- 2026-12-15: iPhone tabs: Home, Search, Media, On This Device, Tracking. Settings tab dropped on iPhone (iOS 27.3 on the Duo shows at most 5 tabs, the rest go behind "..."; a search-role tab still counts). Settings stays on the profile button at the top of Home.
- 2026-12-14: GPL video player fix = LGPL rebuild of libmpv. AVPlayer-only and asking copyright holders are ruled out
- 2026-12-14: MPVUI fork lives in the DadMadeAnApp GitHub org (public), not MrDadpool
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
