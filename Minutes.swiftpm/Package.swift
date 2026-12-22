// swift-tools-version: 6.0

// Swift Playground で開くための設定。端末内の AI (GGUF) は Playground では動かないので、
// 使う時はひとつ上のフォルダの Minutes.xcodeproj から iPad に入れる。
import AppleProductTypes
import PackageDescription

let package = Package(
    name: "Minutes",
    defaultLocalization: "ja",
    platforms: [.iOS("26.0")],
    products: [
        .iOSApplication(
            name: "Minutes",
            targets: ["AppModule"],
            bundleIdentifier: "jp.jugyogijiroku.minutes",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .asset("AccentColor"),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .portraitUpsideDown, .landscapeLeft, .landscapeRight],
            capabilities: [
                .microphone(purposeString: "授業を録音するために使います。"),
                .speechRecognition(purposeString: "授業の録音を文字にするために使います。"),
                .outgoingNetworkConnections(),
            ],
            additionalInfoPlistContentFilePath: "AppInfo.plist"
        )
    ],
    targets: [
        .executableTarget(name: "AppModule", path: "Sources")
    ],
    swiftLanguageModes: [.v5]
)
