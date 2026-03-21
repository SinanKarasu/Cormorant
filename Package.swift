// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Cormorant",
    products: [
        .library(
            name: "Cormorant",
            targets: ["Cormorant"]
        ),
    ],
    targets: [
        .target(
            name: "Cormorant",
            resources: [
                .copy("stdlib"),
            ]
        ),
        .testTarget(
            name: "CormorantTests",
            dependencies: ["Cormorant"],
            resources: [
                .copy("SupportingFiles"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
