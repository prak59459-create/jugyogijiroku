// swift-tools-version: 6.0

// GGUF モデルを動かす llama.cpp（公式の配布物）
import PackageDescription

let package = Package(
    name: "Llama",
    products: [.library(name: "llama", targets: ["llama"])],
    targets: [
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13368/llama-b13368-xcframework.zip",
            checksum: "00ecc2c07b9f3c8fbbc428015e11757b431eec126ef8761b5f67dc18fa40fef6"
        )
    ]
)
