// swift-tools-version: 6.0

// 画面と録音以外の部分を試験するための設定。アプリは Minutes.swiftpm を Swift Playground で開く。
import PackageDescription

let app = "Minutes.swiftpm"
// アプリの Package.swift と同じ指定
let settings: [SwiftSetting] = [.enableUpcomingFeature("MemberImportVisibility")]

// どの OS でも動く部分
let common: [Target] = [
    .target(name: "MinutesEngine", path: "\(app)/Engine", swiftSettings: settings),
    .target(name: "MinutesTyping", path: "\(app)/Typing", swiftSettings: settings),
    .testTarget(name: "TypingTests", dependencies: ["MinutesTyping"], path: "Tests/TypingTests"),
    .testTarget(name: "EngineTests", dependencies: ["MinutesEngine"], path: "Tests/EngineTests"),
]

// Linux には Apple の部品がないので、GGUF のモデルを動かす部分だけを試験する
#if os(Linux)
let targets: [Target] = common
#else
let targets: [Target] = common + [
    .target(name: "MinutesCore", dependencies: ["MinutesEngine"], path: "\(app)/Core", swiftSettings: settings),
    // 絵を描く所だけ。画面の部品は、iPad でしか動かない。
    .target(name: "MinutesLook", path: "\(app)/Look", sources: ["Art"], swiftSettings: settings),
    .testTarget(name: "LookTests", dependencies: ["MinutesLook"], path: "Tests/LookTests"),
    .testTarget(
        name: "MinutesCoreTests", dependencies: ["MinutesCore", "MinutesEngine"], path: "Tests/MinutesCoreTests", exclude: ["Samples"]),
]
#endif

let package = Package(
    name: "MinutesParts",
    defaultLocalization: "ja",
    platforms: [.macOS("26.0")],
    targets: targets,
    swiftLanguageModes: [.v5]
)
