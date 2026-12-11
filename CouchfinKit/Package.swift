// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CouchfinKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .tvOS(.v17),
    ],
    products: [
        .library(name: "CouchfinKit", targets: ["CouchfinKit"]),
        .library(name: "CouchfinPlex", targets: ["CouchfinPlex"]),
    ],
    dependencies: [
        .package(path: "../Vendor/jellyfin-sdk-swift"),
    ],
    targets: [
        .target(name: "CouchfinKit"),
        .testTarget(name: "CouchfinKitTests", dependencies: ["CouchfinKit"]),
        // Couchfin: a Plex server behind the Jellyfin client. Answers the app's Jellyfin requests from Plex.
        .target(
            name: "CouchfinPlex",
            dependencies: [
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
            ]
        ),
        .testTarget(
            name: "CouchfinPlexTests",
            dependencies: ["CouchfinPlex"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
