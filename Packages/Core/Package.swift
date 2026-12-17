// swift-tools-version: 6.2
// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
  products: [.library(name: "Core", targets: ["Core"])],
  targets: [
    .target(name: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
  ]
)
