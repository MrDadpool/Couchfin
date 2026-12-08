# Couchfin patches to the Google Cast SDK package

Trimmed copy of https://github.com/googlecast/google-cast-ios-sdk at 4.8.6
(104500df8ce2a827ca3b3392bf16877fae413a33). Only the dynamic product is kept. The SDK binary
(`GoogleCastSDK-ios-<version>_dynamic.zip`) is still downloaded from Google by URL and checksum.

Change from upstream `Package.swift`: the `GoogleCastDynamic` target no longer depends on
`gtm-session-fetcher`, and the static product and its binary are dropped.

Why: the dynamic `GoogleCast.framework` already contains its own private copy of GTMSessionFetcher
and references nothing outside itself. Upstream still links a second copy into the app, so the
Objective-C runtime logs "Class GTMSessionFetcher is implemented in both … This may cause spurious
casting failures and mysterious crashes" at every launch.

To update: copy the new upstream `Package.swift` values for the dynamic binary URL and checksum into
this one, and check that the new dynamic binary still has no undefined GTMSession symbols:

    nm -m GoogleCast.xcframework/ios-arm64/GoogleCast.framework/GoogleCast | grep "(undefined).*GTMSession"

No output means it is safe to keep the dependency removed.
