# Couchfin TestFlight (internal only)

Couchfin is shared with family through TestFlight internal testing. It is never released on the App Store.

iOS and tvOS share one bundle ID, `com.dadmadeanapp.couchfin`, so one App Store Connect app record covers both platforms.

## One-time setup

1. In App Store Connect, create the app record: platforms iOS and tvOS, bundle ID `com.dadmadeanapp.couchfin`. The record name must be unique on the store; it can differ from the home-screen name "Couchfin".
2. In Xcode, open `Couchfin.xcodeproj` and check Signing & Capabilities on the `Couchfin iOS` and `Couchfin tvOS` targets. Automatic signing creates the App ID. The team comes from `XcodeConfig/DevelopmentTeam.xcconfig` (gitignored).
3. In App Store Connect, open Users and Access and add each family member as a user on the team. Internal testers must be team users.
4. In the app record, open TestFlight, create an internal group (for example "Family") and add those users.

## Each build

1. Bump the build number. Version (`MARKETING_VERSION`) and build (`CURRENT_PROJECT_VERSION`) are set per target in the project build settings, both platforms. Every upload needs a build number higher than the last one for that version.
2. In Xcode, choose the `Couchfin` scheme and the "Any iOS Device (arm64)" destination, then Product → Archive.
3. In Organizer, select the archive → Distribute App → TestFlight Internal Only → Distribute.
4. Repeat steps 2 and 3 with the `Couchfin tvOS` scheme and "Any tvOS Device".
5. When processing finishes in App Store Connect, add the build to the family group. Testers get it in the TestFlight app on iPhone, iPad and Apple TV.

Uploads are always done by hand in Organizer. Nothing in this repo uploads builds: the upstream `testflight.yml` workflow only runs in `jellyfin/Swiftfin`, and the fastlane upload lanes are not used.

## Apple TV

TestFlight on Apple TV is a separate app from the tvOS App Store. Testers sign in with the Apple Account they were invited with.
