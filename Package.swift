// swift-tools-version:5.9
import PackageDescription
let package = Package(
  name: "faagma", platforms: [.macOS(.v14)],
  targets: [
    .systemLibrary(name: "CZstd"),
    .target(name: "FigCodec", dependencies: ["CZstd"],
            // Swift would otherwise check at every use of a layer's values that nobody else is changing them.
            swiftSettings: [.unsafeFlags(["-enforce-exclusivity=unchecked"], .when(configuration: .release))],
            linkerSettings: [.unsafeFlags(["/opt/homebrew/opt/zstd/lib/libzstd.a"])]),
    .executableTarget(name: "figtool", dependencies: ["FigCodec"]),
    .target(name: "AgentKit"),
    .executableTarget(name: "tern-mcp", dependencies: ["AgentKit"]),
    .executableTarget(name: "Tern", dependencies: ["FigCodec", "AgentKit"]),
  ])
