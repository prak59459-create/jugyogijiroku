// swift-tools-version: 5.9

// iPad の Swift Playground で開くための設定。
// Swift Playground では Info.plist に項目を足せないので、画面を消したまま録音することはできない。
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Minutes",
    defaultLocalization: "ja",
    platforms: [
        .iOS("26.0")
    ],
    products: [
        .iOSApplication(
            name: "Minutes",
            targets: ["AppModule"],
            bundleIdentifier: "jp.jugyogijiroku.minutes",
            teamIdentifier: "",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .asset("AccentColor"),
            supportedDeviceFamilies: [
                .pad
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .microphone(purposeString: "授業を録音するために使います。"),
                .speechRecognition(purposeString: "授業の録音を文字にするために使います。"),
                .reminders(purposeString: "宿題をリマインダーに入れるために使います。"),
                .camera(purposeString: "時間割や黒板の写真を撮るために使います。"),
                .faceID(purposeString: "アプリの鍵を開けるために使います。")
            ],
            appCategory: .productivity
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "Sources",
            resources: [
                // キーボードが使う、かな漢字変換の辞書
                .process("Resources")
            ],
            swiftSettings: [
                // 各ファイルが import した部品だけを探すので、iPad でのビルドが速くなる
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        )
    ]
)
