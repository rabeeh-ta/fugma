// swift-tools-version:5.9
import PackageDescription
let package = Package(
  name: "faagma", platforms: [.macOS(.v14)],
  targets: [
    .systemLibrary(name: "CZstd"),
    .target(name: "FigCodec", dependencies: ["CZstd"],
            linkerSettings: [.unsafeFlags(["/opt/homebrew/opt/zstd/lib/libzstd.a"])]),
    .executableTarget(name: "figtool", dependencies: ["FigCodec"]),
    .executableTarget(name: "Tern", dependencies: ["FigCodec"]),
  ])
