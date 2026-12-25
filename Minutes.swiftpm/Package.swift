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
                .camera(purposeString: "時間割や黒板の写真を撮るために使います。")
            ],
            appCategory: .productivity
        )
    ],
    // Swift Playground は、部分ごとにまとめて組み立てる。使えるメモリは 1 GB までで、アプリが 1 つのままだと足りず「Build failed」になるので、分けてある。
    // MemberImportVisibility は、各ファイルが import した部品だけを探すので、ビルドが速くなる。
    targets: [
        // そのほかの画面と、アプリの始まり
        .executableTarget(
            name: "AppModule",
            dependencies: ["MinutesEngine", "MinutesCore", "MinutesLook", "MinutesModel", "MinutesNotebook"],
            path: "Sources",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // 端末内の AI のモデルを動かす
        .target(
            name: "MinutesEngine",
            path: "Engine",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // データの保存、同期、文字起こし、議事録づくり
        .target(
            name: "MinutesCore",
            dependencies: ["MinutesEngine"],
            path: "Core",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // 着せかえの色、字体、手描きの絵と、その動き
        .target(
            name: "MinutesArt",
            path: "Art",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // 着せかえの画面の部品
        .target(
            name: "MinutesLook",
            dependencies: ["MinutesArt"],
            path: "Look",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // かな漢字変換
        .target(
            name: "MinutesTyping",
            path: "Typing",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // 録音、処理の順番、設定、アプリの中のキーボード
        .target(
            name: "MinutesModel",
            dependencies: ["MinutesEngine", "MinutesCore", "MinutesLook", "MinutesTyping"],
            path: "Model",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        ),
        // 授業のノートと勉強の画面
        .target(
            name: "MinutesNotebook",
            dependencies: ["MinutesEngine", "MinutesCore", "MinutesLook", "MinutesModel"],
            path: "Notebook",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        )
    ]
)
