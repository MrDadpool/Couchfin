// swift-tools-version:5.7
// Copyright 2026 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// Couchfin: trimmed copy of https://github.com/googlecast/google-cast-ios-sdk 4.8.6.
// See COUCHFIN-PATCHES.md.

import PackageDescription

let package = Package(
  name: "GoogleCast",
  platforms: [
    .iOS(.v16)
  ],
  products: [
    .library(
      name: "GoogleCastDynamic",
      targets: ["GoogleCastDynamic"]
    ),
  ],
  targets: [
    .target(
      name: "GoogleCastDynamic",
      dependencies: [
        .target(name: "GoogleCastDynamicBinary"),
      ],
      path: "Sources/GoogleCastDynamic"
    ),
    .binaryTarget(
      name: "GoogleCastDynamicBinary",
      url: "https://dl.google.com/dl/chromecast/sdk/ios/GoogleCastSDK-ios-4.8.6_dynamic.zip",
      checksum: "55f6c21291a1315c68063f07e7d76225564bff70f2fd38caad135c71d66eb310"
    ),
  ]
)
