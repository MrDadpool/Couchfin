# Couchfin rebrand inventory

What Phase 0 changed from "Swiftfin" / Jellyfin branding to Couchfin, and what was left alone on purpose. Internal names stay "Swiftfin" so upstream rebases stay clean.

## Full rename (2026-12-08)

Everything below "Left alone on purpose" was renamed in one commit, at David's request:

- Folders: `Swiftfin/` → `Couchfin/`, `Swiftfin tvOS/` → `Couchfin tvOS/`, `SwiftfinMacros/` → `CouchfinMacros/`, `Shared/SwiftfinStore/` → `Shared/CouchfinStore/`, `Swiftfin.xcodeproj` → `Couchfin.xcodeproj`.
- Swift names (`CouchfinStore`, `CouchfinApp`, `CouchfinDefaults`, `ImagePipeline.Couchfin`, `Logger.couchfin()`, `L10n.couchfin`…), docs, CI, templates, license headers ("Couchfin is subject to the terms of the Mozilla Public License"; the Jellyfin copyright line is unchanged).
- Saved-data names: `Couchfin.sqlite`, the `couchfinApp` defaults suite and keychain owner, `couchfin-all`. **Installs from before this change start signed out with default settings.**

Still "Swiftfin" because they name the upstream project: URLs and the `jellyfin/Swiftfin` slug, the About "Based on Swiftfin" row (`L10n.basedOnSwiftfin`), `NOTICE.md`, the upstream part of `README.md`, and this history file and `PLAN.md`.

Upstream merges now need rename-aware merging (`git merge -X find-renames`); every upstream file's header line differs.

## Changed

| Area | Where | Change |
| --- | --- | --- |
| Bundle ID | `XcodeConfig/Shared.xcconfig` | `com.dadmadeanapp.couchfin`; screenshot targets `.screenshots` |
| Product, targets, schemes | `Swiftfin.xcodeproj` | `PRODUCT_NAME = Couchfin`; targets `Couchfin iOS`, `Couchfin tvOS`, `Couchfin iOS/tvOS Screenshots`; schemes `Couchfin`, `Couchfin tvOS` |
| Version | `project.pbxproj` | 1.0 (1), both platforms |
| iOS app icon | `Swiftfin/Resources/AppIcons/AppIcon-couchfin.icon` | Single icon; alternate icons removed from build settings; App Icon picker row hidden in `AppSettingsView.swift` |
| tvOS icon and Top Shelf | `Swiftfin tvOS/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets` | All PNGs re-rendered from `Resources/CouchfinBranding/` |
| In-app logo | `Shared/Couchfin/CouchfinBranding.xcassets/couchfin-logo.imageset` | `.jellyfinBlobBlue` → `.couchfinLogo` in `AboutAppView`, `AppSettingsView`, `SettingsView`, `SelectUserView`, tvOS `SplitLoginWindowView` |
| Launch image | `Swiftfin/Resources/Info.plist` | `UILaunchScreen.UIImageName = couchfin-logo` |
| tvOS plist | `Swiftfin tvOS/Resources/Info.plist` | Removed stray `CFBundledisplayTitle = Jellyfin` |
| URL scheme | both `Info.plist`, `Shared/Services/DeepLink.swift` | `swiftfin` → `couchfin`; `jellyfin` kept |
| Client identity | `Shared/Couchfin/CouchfinIdentity.swift`, `JellyfinClient.swift` | Server sees Client "Couchfin"; Keychain-stored DeviceId |
| Device type | `Shared/Extensions/JellyfinAPI/DeviceType.swift` | `couchfin` added to the Apple-device regex |
| Spotlight | `Swiftfin/App/SwiftfinSpotlight.swift` | Domain identifier |
| About links | `Shared/Extensions/URL.swift`, `AboutAppView.swift` | Repo, issues, license → `MrDadpool/Couchfin`; new "Based on Swiftfin" row → upstream |
| Strings | `Translations/*.lproj/Localizable.strings`, `Shared/Strings/ProperNouns.swift` | "Swiftfin" → "Couchfin" in every locale's values; new en key `basedOnSwiftfin`; `Strings.swift` regenerated |
| fastlane | `fastlane/Fastfile.swift` | Bundle ID, scheme and screenshot target names |
| CI | `.github/workflows/ci.yml`, `testflight.yml` | CI schemes renamed; TestFlight workflow runs only in `jellyfin/Swiftfin` |
| Attribution | `NOTICE.md`, `README.md` | Fork notice; upstream README kept for credit |

## Left alone on purpose

- License headers (`// Swiftfin is subject to the terms of the Mozilla Public License`): 881 files. MPL-2.0 requires them.
- Folder names (`Swiftfin/`, `Swiftfin tvOS/`, `SwiftfinMacros/`), `Swiftfin.xcodeproj`.
- Swift type and member names (`SwiftfinStore`, `SwiftfinDefaults`, `SwiftfinApp`, `ImagePipeline.Swiftfin`, `DataCache.Swiftfin`, `Logger.swiftfin()`), dispatch queue labels, cache and log identifiers.
- Localization key names such as `L10n.swiftfin` (values now say "Couchfin").
- The upstream README body below the "About this fork" section.

## Remaining "Swiftfin" references outside license headers

Generated with `git grep -n Swiftfin` over Swift, plist, xcconfig and workflow files, license headers and `Strings.swift` excluded. All are internal identifiers, comments or attribution.

```
.github/ISSUE_TEMPLATE/bug-report.yaml:20:        - label: This issue is **not** already reported on [GitHub](https://github.com/jellyfin/Swiftfin/issues?q=is%3Aopen+is%3Aissue).
.github/ISSUE_TEMPLATE/bug-report.yaml:22:        - label: I have read the [Common Issues](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/common_issues.md) documentation and this issue was not mentioned there.
.github/ISSUE_TEMPLATE/bug-report.yaml:24:        - label: I'm using an up to date version of Swiftfin; We generally do not support previous older versions. If possible, please update to the latest version before opening an issue.
.github/ISSUE_TEMPLATE/bug-report.yaml:45:        1. Open Swiftfin and navigate to your library
.github/ISSUE_TEMPLATE/bug-report.yaml:69:      description: The version of the installed Swiftfin app.
.github/ISSUE_TEMPLATE/feature-request.yaml:17:        - label: This feature has **not** already been requested on [GitHub](https://github.com/jellyfin/Swiftfin/issues?q=is%3Aissue%20state%3Aopen%20type%3AFeature).
.github/ISSUE_TEMPLATE/feature-request.yaml:40:        I am looking for Swiftfin to support Music Libraries and Playlists. Ideally, this would use a folder structure so I would be able to see Artist > Album > Song.
.github/workflows/ci.yml:67:          key: spm-v1-${{ runner.os }}-${{ runner.arch }}-${{ env.XCODE_VERSION }}-${{ matrix.scheme }}-${{ hashFiles('Swiftfin.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved') }}
.github/workflows/testflight.yml:41:    if: github.repository == 'jellyfin/Swiftfin'
.github/workflows/testflight.yml:44:      IOS_SCHEME: "Swiftfin"
.github/workflows/testflight.yml:45:      TVOS_SCHEME: "Swiftfin tvOS"
.github/workflows/testflight.yml:145:          key: spm-v1-${{ runner.os }}-${{ runner.arch }}-${{ steps.xcode.outputs.version }}-${{ matrix.scheme }}-${{ hashFiles('Swiftfin.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved') }}
Shared/App/SwiftfinApp+configure.swift:16:extension SwiftfinApp {
Shared/App/SwiftfinApp+configure.swift:25:                    .appending(SwiftfinConsoleHandler())
Shared/App/SwiftfinApp+configure.swift:35:        CoreStoreDefaults.dataStack = SwiftfinStore.dataStack
Shared/App/SwiftfinApp+configure.swift:36:        CoreStoreDefaults.logger = SwiftfinCorestoreLogger()
Shared/App/SwiftfinApp+configure.swift:49:        ImagePipeline.shared = .Swiftfin.posters
Shared/Components/UserButton.swift:149:                pipeline: .Swiftfin.local
Shared/Components/UserButton.swift:170:                pipeline: .Swiftfin.local
Shared/Components/UserProfileImage/UserProfileHeroImage.swift:29:    var pipeline: ImagePipeline = .Swiftfin.posters
Shared/Components/UserProfileImage/UserProfileHeroImage.swift:44:                            pipeline: userSession?.user.id == user.id ? .Swiftfin.local : .Swiftfin.posters
Shared/Components/UserProfileImage/UserProfileImage.swift:23:    var pipeline: ImagePipeline = .Swiftfin.posters
Shared/Coordinators/Root/RootCoordinator.swift:50:            try await SwiftfinStore.setupDataStack()
Shared/Extensions/JellyfinAPI/BaseItemDto/BaseItemDto.swift:238:        guard let firstImage = await ImagePipeline.Swiftfin.other.loadFirstImage(from: nowPlayingImageSources) else {
Shared/Extensions/JellyfinAPI/DeviceType.swift:94:        // Apple devices: iOS, tvOS, iPadOS, Swiftfin, Couchfin, or Infuse
Shared/Extensions/Nuke/DataCache.swift:19:    enum Swiftfin {}
Shared/Extensions/Nuke/DataCache.swift:22:extension DataCache.Swiftfin {
Shared/Extensions/Nuke/ImagePipeline.swift:17:    enum Swiftfin {}
Shared/Extensions/Nuke/ImagePipeline.swift:63:extension ImagePipeline.Swiftfin {
Shared/Extensions/Nuke/ImagePipeline.swift:67:    static let posters: ImagePipeline = ImagePipeline(delegate: SwiftfinImagePipelineDelegate()) { config in
Shared/Extensions/Nuke/ImagePipeline.swift:68:        config.dataCache = DataCache.Swiftfin.posters
Shared/Extensions/Nuke/ImagePipeline.swift:82:    static let local: ImagePipeline = ImagePipeline(delegate: SwiftfinImagePipelineDelegate()) { config in
Shared/Extensions/Nuke/ImagePipeline.swift:83:        config.dataCache = DataCache.Swiftfin.local
Shared/Extensions/Nuke/ImagePipeline.swift:99:final class SwiftfinImagePipelineDelegate: ImagePipeline.Delegate {
Shared/Extensions/UIDevice+PlaybackCapabilities.swift:22:        /// Indicates Swiftfin handle Dolby Vision content (`false`) or should it be tone mapped by the server (`true`).
Shared/Extensions/UIDevice+PlaybackCapabilities.swift:27:        /// Indicates Swiftfin handle HDR content (`false`) or should it be tone mapped by the server (`true`).
Shared/Extensions/UIInterfaceOrientationMask.swift:11:import SwiftfinMacros
Shared/Extensions/URL.swift:25:    static let swiftfinUpstreamGithub: URL = URL(string: "https://github.com/jellyfin/Swiftfin")!
Shared/Extensions/URLSessionConfiguration.swift:14:    /// configuration with values for Swiftfin.
Shared/Logging/Logging.swift:19:struct SwiftfinConsoleHandler: LogHandler {
Shared/Logging/NetworkLogger.swift:13:private let redactedMessage = "<Redacted by Swiftfin>"
Shared/Logging/SwiftfinCorestoreLogger.swift:12:struct SwiftfinCorestoreLogger: CoreStoreLogger {
Shared/Objects/ItemFilter/ItemSortBy.swift:79:    /// All `ItemSortBy` cases supported in Swiftfin
Shared/Objects/NetworkConnectionContext.swift:44:        let queue = DispatchQueue(label: "Swiftfin.NetworkConnectionContext")
Shared/Objects/Utilities.swift:14:@_exported import SwiftfinMacros
Shared/Services/ServerConnectionManager.swift:63:    private let queue = DispatchQueue(label: "Swiftfin.ServerConnectionMonitor")
Shared/SwiftfinStore/StoredValue/_Observable/SQLObservable.swift:73:        if let values = try? SwiftfinStore.dataStack.fetchAll(clause), let first = values.first {
Shared/SwiftfinStore/StoredValue/_Observable/SQLObservable.swift:74:            let publisher = first.asPublisher(in: SwiftfinStore.dataStack)
Shared/SwiftfinStore/SwiftfinStore+AnyData.swift:22:        let values = try SwiftfinStore.dataStack
Shared/SwiftfinStore/SwiftfinStore+AnyData.swift:44:        try SwiftfinStore.dataStack.perform { transaction in
Shared/SwiftfinStore/SwiftfinStore+AnyData.swift:94:        try SwiftfinStore.dataStack.perform { transaction in
Shared/SwiftfinStore/SwiftfinStore+AnyData.swift:106:        try SwiftfinStore.dataStack.perform { transaction in
Shared/SwiftfinStore/SwiftfinStore+AnyData.swift:118:        try SwiftfinStore.dataStack.perform { transaction in
Shared/SwiftfinStore/SwiftfinStore+ServerState.swift:15:extension SwiftfinStore.State {
Shared/SwiftfinStore/SwiftfinStore.swift:15:typealias AnyStoredData = SwiftfinStore.V3.AnyData
Shared/SwiftfinStore/SwiftfinStore.swift:17:typealias ServerState = SwiftfinStore.State.Server
Shared/SwiftfinStore/SwiftfinStore.swift:18:typealias UserState = SwiftfinStore.State.User
Shared/SwiftfinStore/SwiftfinStore.swift:20:enum SwiftfinStore {
Shared/SwiftfinStore/SwiftfinStore.swift:31:extension SwiftfinStore {
Shared/SwiftfinStore/SwiftfinStore.swift:68:            fileName: "Swiftfin.sqlite"
Shared/SwiftfinStore/SwiftfinStore.swift:168:        let servers = try sourceStack.fetchAll(From<SwiftfinStore.V1.StoredServer>())
Shared/SwiftfinStore/SwiftfinStore.swift:178:        let users = try sourceStack.fetchAll(From<SwiftfinStore.V1.StoredUser>())
Shared/SwiftfinStore/SwiftfinStore.swift:201:            var v2ServersByID: [String: SwiftfinStore.V2.StoredServer] = [:]
Shared/SwiftfinStore/SwiftfinStore.swift:203:                let newServer = transaction.create(Into<SwiftfinStore.V2.StoredServer>())
Shared/SwiftfinStore/SwiftfinStore.swift:215:                let newUser = transaction.create(Into<SwiftfinStore.V2.StoredUser>())
Shared/SwiftfinStore/SwiftfinStore.swift:236:        return try sourceStack.fetchAll(From<SwiftfinStore.V2.AnyData>())
Shared/SwiftfinStore/SwiftfinStore.swift:259:                let ownerFilter: Where<SwiftfinStore.V3.AnyData> = Where(\.$ownerID == ownerID)
Shared/SwiftfinStore/SwiftfinStore.swift:260:                let fieldFilter: Where<SwiftfinStore.V3.AnyData> = Where(\.$field == field)
Shared/SwiftfinStore/SwiftfinStore.swift:261:                let keyFilter: Where<SwiftfinStore.V3.AnyData> = Where(\.$key == key)
Shared/SwiftfinStore/SwiftfinStore.swift:263:                    From<SwiftfinStore.V3.AnyData>()
Shared/SwiftfinStore/SwiftfinStore.swift:270:                    let newEntry = transaction.create(Into<SwiftfinStore.V3.AnyData>())
Shared/SwiftfinStore/SwiftfinStore.swift:343:        let servers = try sourceStack.fetchAll(From<SwiftfinStore.V2.StoredServer>()).map(\.state)
Shared/SwiftfinStore/SwiftfinStore.swift:344:        let users = try sourceStack.fetchAll(From<SwiftfinStore.V2.StoredUser>()).map(\.state)
Shared/SwiftfinStore/SwiftinStore+UserState.swift:16:extension SwiftfinStore.State {
Shared/SwiftfinStore/V1Schema/SwiftfinStore+V1.swift:12:extension SwiftfinStore.V1 {
Shared/SwiftfinStore/V1Schema/V1AccessTokenModel.swift:12:extension SwiftfinStore.V1 {
Shared/SwiftfinStore/V1Schema/V1ServerModel.swift:12:extension SwiftfinStore.V1 {
Shared/SwiftfinStore/V1Schema/V1UserModel.swift:12:extension SwiftfinStore.V1 {
Shared/SwiftfinStore/V2Schema/SwiftfinStore+V2.swift:14:extension SwiftfinStore.V2 {
Shared/SwiftfinStore/V2Schema/V2AnyData.swift:16:extension SwiftfinStore.V2 {
Shared/SwiftfinStore/V2Schema/V2ServerModel.swift:14:extension SwiftfinStore.V2 {
Shared/SwiftfinStore/V2Schema/V2UserModel.swift:13:extension SwiftfinStore.V2 {
Shared/SwiftfinStore/V3Schema/SwiftfinStore+V3.swift:12:extension SwiftfinStore.V3 {
Shared/SwiftfinStore/V3Schema/V3AnyData.swift:12:extension SwiftfinStore.V3 {
Shared/ViewModels/ImageViewModel/FileImageUpload.swift:26:    private static let queue = DispatchQueue(label: "Swiftfin.FileImageUpload", qos: .userInitiated)
Shared/ViewModels/ImageViewModel/UserImageViewModel.swift:96:                await ImagePipeline.Swiftfin.local.removeItem(for: url)
Shared/ViewModels/ImageViewModel/UserImageViewModel.swift:97:                await ImagePipeline.Swiftfin.posters.removeItem(for: url)
Shared/Views/AboutAppView.swift:102:                    L10n.basedOnSwiftfin,
Shared/Views/AboutAppView.swift:109:                Text(L10n.basedOnSwiftfin)
Shared/Views/SelectUserView/Components/SelectUserView+ListView.swift:62:                                pipeline: .Swiftfin.local
Shared/Views/SelectUserView/SelectUserView.swift:165:                    .pipeline(.Swiftfin.local)
Swiftfin tvOS/App/SwiftfinApp.swift:12:struct SwiftfinApp: App {
Swiftfin/App/SwiftfinApp.swift:13:struct SwiftfinApp: App {
Swiftfin/App/SwiftfinApp.swift:24:            await SwiftfinSpotlight.addSwiftfinToSpotlight()
Swiftfin/App/SwiftfinSpotlight.swift:12:enum SwiftfinSpotlight {
Swiftfin/App/SwiftfinSpotlight.swift:15:    static func addSwiftfinToSpotlight() async {
Swiftfin/App/SwiftfinSpotlight.swift:25:        let mainIndex = CSSearchableIndex(name: "SwiftfinAppIndex")
Swiftfin/Components/SettingsBarButton.swift:28:                    pipeline: .Swiftfin.local
Swiftfin/Views/AdminDashboardView/Plugins/PluginsView/Components/PluginRow.swift:29:                .pipeline(.Swiftfin.other)
Swiftfin/Views/ItemEditorView/ItemImages/ItemImageDetailView.swift:43:                        .pipeline(.Swiftfin.other)
Swiftfin/Views/ItemEditorView/ItemImages/ItemImagesView.swift:229:                    .pipeline(.Swiftfin.other)
Swiftfin/Views/ItemEditorView/ItemImages/RemoteImageDetailView.swift:36:                    .pipeline(.Swiftfin.other)
SwiftfinMacros/Package.swift:7:    name: "SwiftfinMacros",
SwiftfinMacros/Package.swift:14:        .library(name: "SwiftfinMacros", targets: ["SwiftfinMacros"]),
SwiftfinMacros/Package.swift:21:            name: "SwiftfinMacrosPlugin",
SwiftfinMacros/Package.swift:27:        .target(name: "SwiftfinMacros", dependencies: ["SwiftfinMacrosPlugin"]),
SwiftfinMacros/Package.swift:29:            name: "SwiftfinMacrosTests",
SwiftfinMacros/Package.swift:31:                "SwiftfinMacros",
SwiftfinMacros/Package.swift:32:                "SwiftfinMacrosPlugin",
SwiftfinMacros/Sources/SwiftfinMacros/DefaultDecodable.swift:12:public macro DefaultDecodable() = #externalMacro(module: "SwiftfinMacrosPlugin", type: "DefaultDecodableMacro")
SwiftfinMacros/Sources/SwiftfinMacros/OptionSet.swift:13:public macro OptionSet<RawValue: FixedWidthInteger>() = #externalMacro(module: "SwiftfinMacrosPlugin", type: "OptionSetMacro")
SwiftfinMacros/Sources/SwiftfinMacrosPlugin/SwiftfinMacrosPlugin.swift:13:struct SwiftfinMacrosPlugin: CompilerPlugin {
SwiftfinMacros/Tests/SwiftfinMacrosTests/DefaultDecodableMacroTests.swift:9:@testable import SwiftfinMacrosPlugin
SwiftfinMacros/Tests/SwiftfinMacrosTests/DefaultDecodableTests.swift:10:import SwiftfinMacros
SwiftfinMacros/Tests/SwiftfinMacrosTests/OptionSetMacroTests.swift:9:@testable import SwiftfinMacrosPlugin
SwiftfinMacros/Tests/SwiftfinMacrosTests/OptionSetTests.swift:10:import SwiftfinMacros
SwiftfinMacros/Tests/SwiftfinMacrosTests/OptionSetTests.swift:50:@SwiftfinMacros.OptionSet<Swift.Int>
Tools/Translations/FindUnusedStrings.swift:12:let directoriesToScan = ["./Shared", "./Swiftfin", "./Swiftfin tvOS", "./Tools/Screenshots"]
fastlane/Fastfile.swift:92:    private let xcodeProject = "Swiftfin.xcodeproj"
```
