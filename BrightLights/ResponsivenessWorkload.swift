#if DEBUG
import BrightLightsSchema
import Dependencies
import Foundation
import OSLog
import IssueReporting
import SQLiteData

enum ResponsivenessWorkload: String {
  case labels
  case pictures

  static let argument = "-BrightLightsResponsivenessWorkload"
  static let mapBehindArgument = "-BrightLightsResponsivenessMapBehind"
  static let settleInterval: Duration = .seconds(1)

  static var current: Self? {
    let arguments = ProcessInfo.processInfo.arguments
    guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1) else { return nil }
    return Self(rawValue: arguments[index + 1])
  }

  static var mapBehindDetail: Bool {
    ProcessInfo.processInfo.arguments.contains(mapBehindArgument)
  }

  static let signposter = OSSignposter(
    subsystem: "com.jonphillips.BrightLights.perf", category: "PointsOfInterest"
  )
  static let logger = Logger(subsystem: "com.jonphillips.BrightLights.perf", category: "Workload")

  static func beginInterval(_ name: StaticString) -> OSSignpostIntervalState {
    signposter.beginInterval(name, id: signposter.makeSignpostID())
  }

  static func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) {
    signposter.endInterval(name, state)
  }

  static func elapsedMilliseconds(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) -> Int64 {
    let components = start.duration(to: end).components
    return components.seconds * 1_000 + components.attoseconds / 1_000_000_000_000_000
  }
}

@MainActor
enum PlacePictureControlOperations {
  static func makeCover(_ id: UUID, using database: any DatabaseWriter) -> Bool {
    withErrorReporting("Couldn't update pictures.") {
      try database.write { db in try PlaceImageOperations.makeCover(id, in: db) }
    } != nil
  }

  static func move(placeID: UUID, from offsets: IndexSet, to destination: Int, using database: any DatabaseWriter) -> Bool {
    withErrorReporting("Couldn't update pictures.") {
      try database.write { db in
        try PlaceImageOperations.move(placeID: placeID, fromOffsets: offsets, toOffset: destination, in: db)
      }
    } != nil
  }

  static func remove(_ id: UUID, using database: any DatabaseWriter) -> Bool {
    withErrorReporting("Couldn't update pictures.") {
      try database.write { db in try PlaceImageOperations.remove(id, in: db) }
    } != nil
  }
}
#endif
