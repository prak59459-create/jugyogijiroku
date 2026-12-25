// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "BunkatsuTest",
    defaultLocalization: "ja",
    platforms: [
        .iOS("26.0")
    ],
    products: [
        .iOSApplication(
            name: "BunkatsuTest",
            targets: ["AppModule"],
            bundleIdentifier: "jp.jugyogijiroku.bunkatsutest",
            teamIdentifier: "",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .leaf),
            accentColor: .presetColor(.green),
            supportedDeviceFamilies: [
                .pad
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            dependencies: ["Moji", "Suuji"],
            path: "Sources",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        .target(
            name: "Moji",
            dependencies: ["Suuji"],
            path: "Moji",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        .target(
            name: "Suuji",
            path: "Suuji",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        )
    ]
)
