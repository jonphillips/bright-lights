// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "BrightLightsMCP",
  platforms: [.macOS("26.0")],
  products: [.executable(name: "brightlights-mcp", targets: ["BrightLightsMCP"])],
  dependencies: [
    .package(path: "../BrightLightsLibrary"),
    .package(path: "../../jon-platform/packages/OpeningHoursKit"),
    .package(path: "../../jon-platform/Vendor/sqlite-data"),
    .package(path: "../../jon-platform/packages/ChatAccessKit"),
    .package(path: "../../jon-platform/packages/MCPServerKit"),
    .package(path: "../../jon-platform/packages/LLMHandoffKit"),
    .package(path: "../../jon-platform/packages/MapPlacesKit")
  ],
  targets: [
    .target(name: "BrightLightsMCPServer", dependencies: [
      .product(name: "BrightLightsSchema", package: "BrightLightsLibrary"),
      .product(name: "BrightLightsPlaces", package: "BrightLightsLibrary"),
      .product(name: "OpeningHoursKit", package: "OpeningHoursKit"),
      .product(name: "SQLiteData", package: "sqlite-data"),
      .product(name: "ChatAccessKit", package: "ChatAccessKit"),
      .product(name: "MCPServerKit", package: "MCPServerKit"),
      .product(name: "LLMHandoffKit", package: "LLMHandoffKit"),
      .product(name: "MapPlacesKit", package: "MapPlacesKit")
    ]),
    .executableTarget(name: "BrightLightsMCP", dependencies: [
      "BrightLightsMCPServer", .product(name: "ChatAccessKit", package: "ChatAccessKit"),
      .product(name: "MCPServerKit", package: "MCPServerKit")
    ]),
    .testTarget(name: "BrightLightsMCPTests", dependencies: [
      "BrightLightsMCPServer", .product(name: "BrightLightsSchema", package: "BrightLightsLibrary"),
      .product(name: "BrightLightsPlaces", package: "BrightLightsLibrary"),
      .product(name: "OpeningHoursKit", package: "OpeningHoursKit"),
      .product(name: "MapPlacesKit", package: "MapPlacesKit"),
      .product(name: "SQLiteData", package: "sqlite-data"),
      .product(name: "MCPServerKit", package: "MCPServerKit")
    ])
  ],
  swiftLanguageModes: [.v6]
)
