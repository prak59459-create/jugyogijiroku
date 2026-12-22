// swift-tools-version: 6.0

// 画面と録音以外の部分を試験するための設定。アプリは Minutes.swiftpm を Swift Playground で開く。
import PackageDescription

let engineTests = Target.testTarget(name: "EngineTests", dependencies: ["MinutesCore"], path: "Tests/EngineTests")
// アプリの Package.swift と同じ指定
let settings: [SwiftSetting] = [.enableUpcomingFeature("MemberImportVisibility")]

// Linux には Apple の部品がないので、GGUF のモデルを動かす部分 (Engine) だけを試験する
#if os(Linux)
let targets: [Target] = [
    .target(name: "MinutesCore", path: "Minutes.swiftpm/Sources/Engine", swiftSettings: settings),
    engineTests,
]
#else
let targets: [Target] = [
    .target(
        name: "MinutesCore", path: "Minutes.swiftpm/Sources", exclude: ["App", "Views", "Recording", "Assets.xcassets"],
        swiftSettings: settings),
    .testTarget(name: "MinutesCoreTests", dependencies: ["MinutesCore"], path: "Tests/MinutesCoreTests", exclude: ["Samples"]),
    engineTests,
]
#endif

let package = Package(
    name: "MinutesCore",
    defaultLocalization: "ja",
    platforms: [.macOS("26.0")],
    targets: targets,
    swiftLanguageModes: [.v5]
)
