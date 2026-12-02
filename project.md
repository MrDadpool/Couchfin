# Couchfin

Identity: DadMadeAnApp / `com.dadmadeanapp.couchfin` / support@dadmadeanapp.com / privacy@dadmadeanapp.com

Waiting on: you: let Xcode automatic signing create the tvOS profile for com.dadmadeanapp.couchfin (Couchfin tvOS target, Signing & Capabilities)
Next action: Re-run tvOS Release archive once the tvOS profile exists, then commit Phase 0 and start Phase 1 (offline downloads)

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
- Phase 0 rebrand on branch `phase-0-rebrand` (uncommitted, nothing pushed). Paused 2026-12-01 for shutdown.

### Resume here (Phase 0)
Done (uncommitted on `phase-0-rebrand`):
- Bundle ID, product/target/scheme names, versions 1.0 (1), single iOS icon, Info.plists, URL scheme, CouchfinIdentity, DeviceType, DeepLink, Spotlight, About links, all-locale strings (see `Documentation/couchfin-rebrand-inventory.md`)
- 2026-12-02: ran `Tools/Couchfin/render_branding.py` (iOS `.icon`, `couchfin-logo` imageset + Contents.json, tvOS brandassets PNGs); logo swaps to `.couchfinLogo`; About shows "Couchfin" + "Based on Swiftfin" row; App Icon picker hidden; `Strings.swift` regenerated; Fastfile bundle/scheme/target names; CI schemes renamed; `testflight.yml` gated to `jellyfin/Swiftfin`; `NOTICE.md`, README fork section, `Resources/CouchfinBranding/README.md`, `Documentation/couchfin-testflight.md`, `Documentation/couchfin-rebrand-inventory.md`

Built 2026-12-02: iOS + tvOS sim Debug pass; iOS Release archive OK (com.dadmadeanapp.couchfin 1.0 (1), team 27SFL85FT2). Macros trusted in Xcode; SwiftFormat + SwiftLint installed via Brewfile. Build log has repeated "Internal Error: DecodingError.dataCorrupted ... Corrupted JSON" lines from Xcode's package compile jobs; non-fatal, not from our scripts.

Blocked:
- tvOS Release archive: "No profiles for 'com.dadmadeanapp.couchfin' were found ... tvOS App Development provisioning profiles". Needs a profile created via Xcode signing (account action, David only).

Remaining, in order:
1. David: create the tvOS profile (Xcode → `Couchfin tvOS` target → Signing & Capabilities, or Product → Archive with the `Couchfin tvOS` scheme). Retried 2026-12-02: still "No profiles for 'com.dadmadeanapp.couchfin'"; only the iOS Team Provisioning Profile exists. Then Claude re-runs the tvOS archive
2. David commits Phase 0 (`/verify`: repo declares no checks; builds + build-phase SwiftFormat/SwiftLint clean)
3. David checks server dashboard shows "Couchfin" after signing in from the sim or a device

## Next up
- Phase 0: repo setup and rebrand
- Phase 1: offline downloads (iOS)
- Phase 2: auto-download next episodes (iOS)
- Phase 3: Now Playing audit and gaps (iOS + tvOS)
- Phase 4: Top Shelf extension (tvOS)

## Completed
- 2026-12-01: Mapped upstream Swiftfin architecture, wrote PLAN.md

## Decisions (log choices only David can make, with date)
- 2026-12-01: Distribution = personal/family only, Xcode installs + TestFlight internal
- 2026-12-01: Bundle prefix com.dadmadeanapp.couchfin, URL scheme couchfin://, App Group group.com.dadmadeanapp.couchfin
- 2026-12-01: Fork at MrDadpool/Couchfin (created; repo-local git credential helper pushes as MrDadpool)
- 2026-12-01: Versions start 1.0 (1); product/target/scheme names = Couchfin (folders, xcodeproj and Swift type names stay Swiftfin for clean rebases); Downloads tab approved; transcode presets 8/4/1.5 Mbps
- 2026-12-01: Single Couchfin app icon, no alternate icon picker (Claude's call, David deferred)
