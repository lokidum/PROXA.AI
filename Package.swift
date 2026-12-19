// swift-tools-version: 6.2
import Foundation
import PackageDescription

// Test harness only. The shipping app is still compiled by build.sh.
let mac = "apps/macos"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let inputs = ["DesignSystem", "WaveMark.swift"]
let omitted = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(mac).path)
    .filter { !inputs.contains($0) }.sorted()

let package = Package(
    name: "ProxaComponentChecks",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/nalexn/ViewInspector.git", exact: "0.10.5")
    ],
    targets: [
        .target(name: "ProxaPresentation", path: mac, exclude: omitted, sources: inputs),
        .testTarget(
            name: "BubbleTests",
            dependencies: ["ProxaPresentation", .product(name: "ViewInspector", package: "ViewInspector")],
            path: "tools/BubbleTests"
        )
    ]
)
