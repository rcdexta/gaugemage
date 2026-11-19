// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "GaugeMage",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "GaugeMage", targets: ["Gauges"])],
  targets: [
    .target(name: "MacProbe", linkerSettings: [.linkedFramework("IOKit")]),
    .executableTarget(name: "Gauges", dependencies: ["MacProbe"]),
    .testTarget(name: "GaugesTests", dependencies: ["Gauges"]),
  ]
)
