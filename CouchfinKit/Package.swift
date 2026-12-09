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
    ],
    targets: [
        .target(name: "CouchfinKit"),
        .testTarget(name: "CouchfinKitTests", dependencies: ["CouchfinKit"]),
    ],
    swiftLanguageModes: [.v6]
)
