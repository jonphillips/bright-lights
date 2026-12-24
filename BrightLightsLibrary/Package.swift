// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "BrightLightsLibrary",
  platforms: [.macOS("26.0"), .iOS("26.0")],
  products: [
    .library(name: "BrightLightsExtraction", targets: ["BrightLightsExtraction"]),
    .library(name: "BrightLightsSchema", targets: ["BrightLightsSchema"]),
    .library(name: "BrightLightsPlaces", targets: ["BrightLightsPlaces"]),
    .library(name: "BrightLightsTaste", targets: ["BrightLightsTaste"]),
    .library(name: "BrightLightsChecking", targets: ["BrightLightsChecking"])
  ],
  dependencies: [
    .package(path: "../../jon-platform/packages/LLMClientKit"),
    .package(path: "../../jon-platform/Vendor/sqlite-data"),
    .package(path: "../../jon-platform/packages/WebExtractorKit"),
    .package(path: "../../jon-platform/packages/MapPlacesKit"),
    .package(path: "../../jon-platform/packages/ImagingKit"),
    .package(path: "../../jon-platform/packages/PageImagesKit"),
    .package(path: "../../jon-platform/packages/OpeningHoursKit"),
    .package(path: "../../jon-platform/packages/ChatAccessKit"),
    .package(path: "../../jon-platform/packages/LLMHandoffKit"),
    .package(path: "../../jon-platform/packages/BookingWindowKit"),
    .package(path: "../../jon-platform/packages/CalendarKit"),
    .package(path: "../../jon-platform/packages/CloudSyncKit"),
    .package(url: "https://github.com/groue/GRDB.swift", from: "7.6.0"),
    .package(url: "https://github.com/pointfreeco/swift-custom-dump", from: "1.3.3"),
    .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.0.0"),
    .package(url: "https://github.com/pointfreeco/swift-sharing", from: "2.0.0")
  ],
  targets: [
    .target(
      name: "BrightLightsExtraction",
      dependencies: [
        .product(name: "LLMClientKit", package: "LLMClientKit"),
        .product(name: "Dependencies", package: "swift-dependencies")
      ]
    ),
    .target(
      name: "BrightLightsChecking",
      dependencies: [
        "BrightLightsExtraction", "BrightLightsSchema",
        .product(name: "SQLiteData", package: "sqlite-data"),
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "WebExtractorKit", package: "WebExtractorKit"),
        .product(name: "LLMClientKit", package: "LLMClientKit"),
        .product(name: "OpeningHoursKit", package: "OpeningHoursKit")
      ],
      resources: [.copy("Resources/spacecraftScroll.js")]
    ),
    .target(
      name: "BrightLightsTaste",
      dependencies: [
        "BrightLightsSchema",
        .product(name: "LLMClientKit", package: "LLMClientKit")
      ]
    ),
    .target(
      name: "BrightLightsPlaces",
      dependencies: [
        "BrightLightsSchema", "BrightLightsExtraction",
        .product(name: "MapPlacesKit", package: "MapPlacesKit"),
        .product(name: "ImagingKit", package: "ImagingKit"),
        .product(name: "PageImagesKit", package: "PageImagesKit"),
        .product(name: "LLMClientKit", package: "LLMClientKit"),
        .product(name: "SQLiteData", package: "sqlite-data"),
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "OpeningHoursKit", package: "OpeningHoursKit"),
        .product(name: "BookingWindowKit", package: "BookingWindowKit"),
        .product(name: "CalendarKit", package: "CalendarKit"),
        .product(name: "CalendarKitEventKit", package: "CalendarKit"),
        .product(name: "ChatAccessKit", package: "ChatAccessKit"),
        .product(name: "LLMHandoffKit", package: "LLMHandoffKit")
      ],
      exclude: ["Resources/README.md"],
      resources: [.copy("Resources/nyc-neighborhoods.json")]
    ),
    .target(
      name: "BrightLightsSchema",
      dependencies: [
        "BrightLightsExtraction",
        .product(name: "GRDB", package: "GRDB.swift"),
        .product(name: "CloudSyncKit", package: "CloudSyncKit"),
        .product(name: "MapPlacesKit", package: "MapPlacesKit"),
        .product(name: "ImagingKit", package: "ImagingKit"),
        .product(name: "SQLiteData", package: "sqlite-data"),
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "OpeningHoursKit", package: "OpeningHoursKit"),
        .product(name: "BookingWindowKit", package: "BookingWindowKit"),
        .product(name: "Sharing", package: "swift-sharing")
      ],
      resources: [.copy("Resources/registry.json")]
    ),
    .testTarget(
      name: "BrightLightsExtractionTests",
      dependencies: [
        "BrightLightsExtraction",
        "BrightLightsPlaces",
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
        .product(name: "CustomDump", package: "swift-custom-dump")
      ],
      resources: [.copy("Fixtures")]
    ),
    .testTarget(
      name: "BrightLightsCheckingTests",
      dependencies: [
        "BrightLightsChecking", "BrightLightsSchema", "BrightLightsExtraction",
        .product(name: "SQLiteData", package: "sqlite-data"),
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
        .product(name: "LLMClientKit", package: "LLMClientKit"),
        .product(name: "OpeningHoursKit", package: "OpeningHoursKit")
      ],
      resources: [.copy("Fixtures")]
    ),
    .testTarget(
      name: "BrightLightsSchemaTests",
      dependencies: [
        "BrightLightsSchema", "BrightLightsExtraction",
        .product(name: "OpeningHoursKit", package: "OpeningHoursKit"),
        .product(name: "ImagingKit", package: "ImagingKit"),
        .product(name: "GRDB", package: "GRDB.swift"),
        .product(name: "SQLiteData", package: "sqlite-data"),
        .product(name: "CustomDump", package: "swift-custom-dump"),
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
        .product(name: "BookingWindowKit", package: "BookingWindowKit"),
        .product(name: "Sharing", package: "swift-sharing")
      ]
    ),
    .testTarget(
      name: "BrightLightsTasteTests",
      dependencies: ["BrightLightsTaste", "BrightLightsSchema"]
    ),
    .testTarget(
      name: "BrightLightsPlacesTests",
      dependencies: [
        "BrightLightsPlaces", "BrightLightsSchema", "BrightLightsExtraction",
        .product(name: "OpeningHoursKit", package: "OpeningHoursKit"),
        .product(name: "LLMClientKit", package: "LLMClientKit"),
        .product(name: "PageImagesKit", package: "PageImagesKit"),
        .product(name: "ChatAccessKit", package: "ChatAccessKit"),
        .product(name: "CalendarKit", package: "CalendarKit"),
        .product(name: "CalendarKitEventKit", package: "CalendarKit"),
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
        .product(name: "CustomDump", package: "swift-custom-dump")
      ]
    )
  ]
)
