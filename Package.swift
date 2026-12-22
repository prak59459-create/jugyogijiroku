// swift-tools-version: 6.2

// 画面と録音以外の部分を Mac で試験するための設定。
// アプリは Minutes.xcodeproj か Minutes.swiftpm で開く。
import PackageDescription

let package = Package(
    name: "MinutesCore",
    defaultLocalization: "ja",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: "Llama")],
    targets: [
        .target(
            name: "MinutesCore",
            dependencies: [.product(name: "llama", package: "Llama")],
            path: "Minutes.swiftpm/Sources",
            exclude: ["App", "Views", "Recording", "Assets.xcassets"]
        ),
        .testTarget(name: "MinutesCoreTests", dependencies: ["MinutesCore"], path: "Tests/MinutesCoreTests", exclude: ["Samples"]),
    ],
    swiftLanguageModes: [.v5]
)
