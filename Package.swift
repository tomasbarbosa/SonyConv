// swift-tools-version:5.9
// Pacote usado para compilar e testar o núcleo da app (ios/SonyConv/Core) fora do Xcode,
// e para a ferramenta de linha de comandos `sonyconv-cli`.
import PackageDescription

let package = Package(
    name: "SonyConv",
    platforms: [.macOS(.v12), .iOS(.v16)],
    products: [
        .library(name: "SonyCore", targets: ["SonyCore"]),
        .executable(name: "sonyconv-cli", targets: ["sonyconv-cli"]),
    ],
    targets: [
        .target(name: "SonyCore", path: "ios/SonyConv/Core"),
        .executableTarget(name: "sonyconv-cli", dependencies: ["SonyCore"], path: "Sources/sonyconv-cli"),
        .testTarget(name: "SonyCoreTests", dependencies: ["SonyCore"], path: "Tests/SonyCoreTests"),
    ]
)
