import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import CoreGraphics
import Dependencies
import DependenciesTestSupport
import Foundation
import ImageIO
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.continuousClock = ImmediateClock()
})
@MainActor
struct ListIconFetcherTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func sharesOnlyWithinHouseholdAndHost() async throws {
    let household = Household(id: UUID())
    let other = Household(id: UUID())
    let lists = [
      makeList(household.id, "https://example.test/a"),
      makeList(household.id, "https://www.example.test/b"),
      makeList(household.id, "https://other.test/c"),
      makeList(other.id, "https://example.test/d")
    ]
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Household.insert { Household.Draft(other) }.execute(db)
      for list in lists { try PlaceList.insert { PlaceList.Draft(list) }.execute(db) }
    }
    let recorder = IconRequests()
    let png = try iconPNG(size: 80)
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, limit in
        await recorder.record(url, limit: limit)
        return PictureFetchResponse(data: url.path == "/bad" ? Data() : png, statusCode: 200, effectiveURL: url, contentType: "image/png")
      })
    } operation: {
      try await ListIconFetcher().fill(householdID: household.id, pageURL: URL(string: lists[0].pageURL)!,
        candidates: ["bad", "good", "third"].map { URL(string: "https://example.test/\($0)")! })
      try await ListIconFetcher().fill(householdID: household.id, pageURL: URL(string: lists[0].pageURL)!,
        candidates: [URL(string: "https://example.test/third")!])
    }
    let saved = try await database.read { db in try lists.map { try PlaceList.find($0.id).fetchOne(db)?.publisherIcon } }
    #expect(saved[0] != nil && saved[0] == saved[1])
    #expect(saved[2] == nil && saved[3] == nil)
    #expect(await recorder.paths == ["/bad", "/good"])
    #expect(await recorder.limits == [1_048_576, 1_048_576])
  }

  @Test func blockedAndSmallImagesDoNotWrite() async throws {
    let household = Household(id: UUID())
    let list = makeList(household.id, "https://example.test/a")
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
    }
    let recorder = IconRequests()
    let png = try iconPNG(size: 32)
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, limit in
        await recorder.record(url, limit: limit)
        return PictureFetchResponse(data: png, statusCode: url.path == "/blocked" ? 429 : 200,
          effectiveURL: url, contentType: "image/png")
      })
    } operation: {
      try await ListIconFetcher().fill(householdID: household.id, pageURL: URL(string: list.pageURL)!,
        candidates: ["small", "blocked", "third"].map { URL(string: "https://example.test/\($0)")! })
    }
    #expect(await recorder.paths == ["/small", "/blocked"])
    #expect(try await database.read { try PlaceList.find(list.id).fetchOne($0)?.publisherIcon } == nil)
  }

  @Test(arguments: [true, false])
  func stopsAtBlockedOrAfterTwoFailures(blocked: Bool) async throws {
    let household = Household(id: UUID())
    let list = makeList(household.id, "https://example.test/a")
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
    }
    let recorder = IconRequests()
    let png = try iconPNG(size: 80)
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, limit in
        await recorder.record(url, limit: limit)
        let status = blocked && url.path == "/first" ? 403 : (url.path == "/third" || blocked ? 200 : 404)
        return PictureFetchResponse(data: png, statusCode: status, effectiveURL: url, contentType: "image/png")
      })
    } operation: {
      try await ListIconFetcher().fill(householdID: household.id, pageURL: URL(string: list.pageURL)!,
        candidates: ["first", "second", "third"].map { URL(string: "https://example.test/\($0)")! })
    }
    #expect(await recorder.paths == (blocked ? ["/first"] : ["/first", "/second"]))
    #expect(try await database.read { try PlaceList.find(list.id).fetchOne($0)?.publisherIcon } == nil)
  }

  @Test func importCopiesKnownHostAndFillPreservesExistingIcons() async throws {
    let household = Household(id: UUID())
    let first = { var list = makeList(household.id, "https://example.test/a"); list.publisherIcon = Data([1]); return list }()
    let second = { var list = makeList(household.id, "https://www.example.test/b"); list.publisherIcon = Data([2]); return list }()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for list in [first, second] { try PlaceList.insert { PlaceList.Draft(list) }.execute(db) }
    }
    let newID = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let recorder = IconRequests()
    let result = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, limit in
        await recorder.record(url, limit: limit)
        throw URLError(.unsupportedURL)
      })
    } operation: {
      let result = try await database.write { db in
        try PlaceListOperations.importList(householdID: household.id, listID: newID, title: "New", publisher: nil,
          pageURL: "https://example.test/new", entries: [], now: now, ids: { UUID() }, in: db)
      }
      try await ListIconFetcher().fill(householdID: household.id, pageURL: URL(string: result.list.pageURL)!,
        candidates: [URL(string: "https://example.test/icon")!])
      return result
    }
    #expect(result.list.publisherIcon != nil)
    let copied = try await database.read { try PlaceList.find(newID).fetchOne($0)?.publisherIcon }
    #expect(copied == result.list.publisherIcon)
    let missing = makeList(household.id, "https://example.test/missing")
    try await database.write { db in try PlaceList.insert { PlaceList.Draft(missing) }.execute(db) }
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, limit in
        await recorder.record(url, limit: limit)
        throw URLError(.unsupportedURL)
      })
    } operation: {
      try await ListIconFetcher().fill(householdID: household.id, pageURL: URL(string: missing.pageURL)!,
        candidates: [URL(string: "https://example.test/icon")!])
    }
    let icons = try await database.read { db in
      try [first.id, second.id, missing.id].map { try PlaceList.find($0).fetchOne(db)?.publisherIcon }
    }
    #expect(icons[0] == Data([1]) && icons[1] == Data([2]) && icons[2] != nil)
    #expect(await recorder.paths.isEmpty)
  }

  private func makeList(_ household: UUID, _ url: String) -> PlaceList {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    return PlaceList(id: UUID(), householdID: household, title: "Example", pageURL: url,
      importedAt: now, createdAt: now, updatedAt: now)
  }
}

private actor IconRequests {
  private(set) var paths: [String] = []
  private(set) var limits: [Int?] = []
  func record(_ url: URL, limit: Int?) { paths.append(url.path); limits.append(limit) }
}

private func iconPNG(size: Int) throws -> Data {
  let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: size, height: size))
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, context.makeImage()!, nil)
  guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
  return data as Data
}
