// swift-tools-version: 6.0

// 画面と録音以外の部分を試験するための設定。アプリは Minutes.swiftpm を Swift Playground で開く。
import PackageDescription

let sources = "Minutes.swiftpm/Sources"
// アプリの Package.swift と同じ指定
let settings: [SwiftSetting] = [.enableUpcomingFeature("MemberImportVisibility")]

// どの OS でも動く部分
let common: [Target] = [
    .target(name: "MinutesTyping", path: "\(sources)/Typing", swiftSettings: settings),
    .testTarget(name: "TypingTests", dependencies: ["MinutesTyping"], path: "Tests/TypingTests"),
    .testTarget(name: "EngineTests", dependencies: ["MinutesCore"], path: "Tests/EngineTests"),
]

// Linux には Apple の部品がないので、GGUF のモデルを動かす部分 (Engine) だけを試験する
#if os(Linux)
let targets: [Target] = common + [
    .target(name: "MinutesCore", path: "\(sources)/Engine", swiftSettings: settings)
]
#else
let targets: [Target] = common + [
    .target(
        name: "MinutesCore", path: sources,
        exclude: ["App", "Views", "Recording", "Keyboard", "Typing", "Resources", "Assets.xcassets"], swiftSettings: settings),
    .testTarget(name: "MinutesCoreTests", dependencies: ["MinutesCore"], path: "Tests/MinutesCoreTests", exclude: ["Samples"]),
]
#endif

let package = Package(
    name: "MinutesCore",
    defaultLocalization: "ja",
    platforms: [.macOS("26.0")],
    targets: targets,
    swiftLanguageModes: [.v5]
)
