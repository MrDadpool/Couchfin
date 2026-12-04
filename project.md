# Couchfin

Identity: DadMadeAnApp / `com.dadmadeanapp.couchfin` / support@dadmadeanapp.com / privacy@dadmadeanapp.com

Waiting on: you (at home): pair Apple TV with Xcode and build Couchfin tvOS to it once so the tvOS profile gets created (steps in project.md)
Next action: David tests On This Device on his phone (Add Files, Open in Couchfin, English audio, resume); then Claude starts Phase 1 Jellyfin downloads. Apple TV pairing still pending for tvOS archive.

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
  - 2026-12-02 sim `iPhone Duo Couchfin` (DCDBC9E3-55F1-439A-AE70-665F8CB16426), sign-in screen only (no server on sim): closed OK (vertical side bar, gear present); DeviceHub pose 2 (hinge drawn bent, likely partially folded) OK; pose 3 (flat open landscape) OK; rotated (inner portrait, horizontal hinge) OK. Pose labels could not be read from DeviceHub. Sign-in and library flows not tested.
  - Upstream issue (not fixed): with no server added, regular-width layout shows no Settings/Advanced gear (`SelectUserView.swift:338` adds it only when `viewLayout.isCompact`; large layout puts it in the user-list bottom toolbar, which `ConnectToJellyfinView` replaces). Same on iPad.
- [ ] Duo screenshots captured: not needed (no App Store release)

Upstream status: partly Duo-ready (upstream ships a Duo screenshot script). Known: iPhone-idiom portrait lock in `RootView.swift:44`, `UIScreen.main` in `NotchReader.swift:98`. Migration of upstream code offered as a separate task.

## In progress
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
- Phase 1b: device files: BUILT 2026-12-04 (see Completed). Left: device test, Files-picker (bookmark) path, sidecar .srt files, Duo open/folded poses
- Phase 2: auto-download next episodes (iOS)
- Phase 3: Now Playing audit and gaps (iOS + tvOS)
- Phase 4: Top Shelf extension (tvOS)

## Completed
- 2026-12-01: Mapped upstream Swiftfin architecture, wrote PLAN.md
- 2026-12-04: Phase 1b device files built (`Swiftfin/Couchfin/LocalFiles/`): On This Device tab + signed-out button, Add Files picker, Documents folder scan, "Open in Couchfin", MKV/MP4 track reader, English-first audio, resume every 5 s + pause/seek/background, watched rule (90% or last 2 min of 10+ min), player runs without a server session. Sim-tested signed out on iPhone Duo (closed): English picked over Japanese default (MKV + MP4), commentary skipped, resume, switch file while playing, watched marking, list UI. Not committed
- 2026-12-04: Streaming audio prefers Jellyfin Preferred Language → device languages (English) over file default; ISO 639-2/B codes mapped; position reported immediately on pause/seek/backgrounding. iOS + tvOS sim build pass, not device-tested, not committed

## Decisions (log choices only David can make, with date)
- 2026-12-01: Distribution = personal/family only, Xcode installs + TestFlight internal
- 2026-12-01: Bundle prefix com.dadmadeanapp.couchfin, URL scheme couchfin://, App Group group.com.dadmadeanapp.couchfin
- 2026-12-01: Fork at MrDadpool/Couchfin (created; repo-local git credential helper pushes as MrDadpool)
- 2026-12-01: Versions start 1.0 (1); product/target/scheme names = Couchfin (folders, xcodeproj and Swift type names stay Swiftfin for clean rebases); Downloads tab approved; transcode presets 8/4/1.5 Mbps
- 2026-12-01: Single Couchfin app icon, no alternate icon picker (Claude's call, David deferred)
- 2026-12-04: Audio default = Jellyfin Preferred Language, then device languages, then server default
- 2026-12-04: Local files = both Couchfin downloads and any device file; "On This Device" tab (Downloads + Files); device files play signed out
