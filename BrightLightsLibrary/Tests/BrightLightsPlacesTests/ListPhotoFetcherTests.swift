import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import CoreGraphics
import Dependencies
import DependenciesTestSupport
import Foundation
import ImageIO
import ImagingKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
  $0.uuid = .incrementing
  $0.continuousClock = ImmediateClock()
})
@MainActor
struct ListPhotoFetcherTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func addsInOrderWithListSourceAndTheURLActuallyFetched() async throws {
    let placeIDs = try await insertPlaces(["First", "Second"])
    let png = try generatedPNG()
    let recorder = PhotoRequestRecorder()
    let photos = [
      PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://one.example.test/first.png?size=small"),
      PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://two.example.test/second.png")
    ]

    let summary = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { return response("User-agent: *", status: 200, url: url) }
        if url.path == "/first.png", url.query == nil { return response("", status: 404, url: url) }
        return response(png, status: 200, url: url, type: "image/png")
      })
    } operation: {
      try await ListPhotoFetcher().fetch(photos)
    }

    #expect(summary.added == 2)
    let images = try await database.read { db in
      try PlaceImage.fetchAll(db).sorted { $0.position < $1.position }
    }
    #expect(images.map(\.placeID) == placeIDs)
    #expect(images.map(\.sourceKind) == [.list, .list])
    #expect(images.map(\.sourceURL) == [
      "https://one.example.test/first.png?size=small", "https://two.example.test/second.png"
    ])
    #expect(await recorder.urls.map(\.absoluteString) == [
      "https://one.example.test/robots.txt", "https://one.example.test/first.png",
      "https://one.example.test/first.png?size=small", "https://two.example.test/robots.txt",
      "https://two.example.test/second.png"
    ])
  }

  @Test func skipsPlacesWithPicturesAndDeletedPlacesAndDeduplicatesBeforeRequesting() async throws {
    let placeIDs = try await insertPlaces(["Has picture", "Needs picture"])
    let missingID = UUID()
    try await database.write { db in
      let fake = ProcessedImage(display: Data([1]), thumbnail: Data([2]), width: 1, height: 1)
      try PlaceImageOperations.addIfNone(fake, to: placeIDs[0], source: .photos, now: .now, id: UUID(), in: db)
    }
    let recorder = PhotoRequestRecorder()
    let photos = [
      PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://skip.example.test/already.png"),
      PlaceListPhoto(placeID: missingID, imageURL: "https://skip.example.test/deleted.png"),
      PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://skip.example.test/one.png"),
      PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://skip.example.test/two.png")
    ]

    let summary = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { return response("", status: 404, url: url) }
        return response("not an image", status: 200, url: url, type: "text/plain")
      })
    } operation: {
      try await ListPhotoFetcher().fetch(photos)
    }

    #expect(summary.failed == 1)
    #expect(summary.alreadyHadPicture == 1)
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/one.png"])
  }

  @Test func readsRobotsOncePerHostPerRunAndSkipsDisallowedPaths() async throws {
    let placeIDs = try await insertPlaces(["One", "Two", "Three"])
    let recorder = PhotoRequestRecorder()
    let fetcher = ListPhotoFetcher()
    let photos = [
      PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://same.example.test/allowed.png"),
      PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://same.example.test/also-allowed.png"),
      PlaceListPhoto(placeID: placeIDs[2], imageURL: "https://other.example.test/blocked.png")
    ]
    let summary = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" {
          let body = url.host == "other.example.test" ? "User-agent: *\nDisallow: /blocked" : "User-agent: *"
          return response(body, status: 200, url: url)
        }
        return response("bad image", status: 200, url: url, type: "image/png")
      })
    } operation: {
      let first = try await fetcher.fetch(photos)
      let second = try await fetcher.fetch(photos)
      return (first, second)
    }

    #expect(summary.0.disallowed == 1)
    #expect(summary.0.failed == 2)
    #expect(summary.1.failed == 2)
    #expect(summary.1.disallowed == 1)
    #expect(await recorder.urls.filter { $0.path == "/robots.txt" }.count == 4)
  }

  @Test func robotsAndImage429StopAsBlockedAndKeepEarlierWrites() async throws {
    let robotPlace = try await insertPlaces(["Robot blocked"])[0]
    let robotResult = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in response("", status: 429, url: url) })
    } operation: {
      try await ListPhotoFetcher().fetch([PlaceListPhoto(placeID: robotPlace, imageURL: "https://rate.example.test/a.png")])
    }
    #expect(robotResult.stopped == .blocked("rate.example.test"))

    let placeIDs = try await insertPlaces(["Written", "Blocked image"])
    let png = try generatedPNG()
    let recorder = PhotoRequestRecorder()
    let imageResult = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { return response("User-agent: *", status: 200, url: url) }
        if url.path == "/written.png" { return response(png, status: 200, url: url, type: "image/png") }
        return response("", status: 429, url: url)
      })
    } operation: {
      try await ListPhotoFetcher().fetch([
        PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://image-rate.example.test/written.png"),
        PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://image-rate.example.test/blocked.png")
      ])
    }
    #expect(imageResult.added == 1)
    #expect(imageResult.stopped == .blocked("image-rate.example.test"))
    #expect(try await database.read { db in try PlaceImage.where { $0.placeID.eq(placeIDs[0]) }.fetchAll(db).count } == 1)
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/written.png", "/blocked.png"])
  }

  @Test func overCapAndNonImageAreFailuresAndUnsupportedSchemesMakeNoRequest() async throws {
    let placeIDs = try await insertPlaces(["Large", "Text", "Data", "FTP"])
    let recorder = PhotoRequestRecorder()
    let summary = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { return response("", status: 404, url: url) }
        if url.path == "/large.png" { return response(Data(repeating: 0, count: 10 * 1024 * 1024 + 1), status: 200, url: url) }
        return response("plain text", status: 200, url: url, type: "text/plain")
      })
    } operation: {
      try await ListPhotoFetcher().fetch([
        PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://limits.example.test/large.png"),
        PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://limits.example.test/text.txt"),
        PlaceListPhoto(placeID: placeIDs[2], imageURL: "data:image/png;base64,AAAA"),
        PlaceListPhoto(placeID: placeIDs[3], imageURL: "ftp://limits.example.test/file.png")
      ])
    }
    #expect(summary.failed == 4)
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/large.png", "/text.txt"])
  }

  @Test func cancellationBetweenPhotosKeepsTheFirstWrite() async throws {
    let placeIDs = try await insertPlaces(["Kept", "Cancelled"])
    let png = try generatedPNG()
    let recorder = PhotoRequestRecorder()
    let clock = TestClock<Duration>()
    let task = withDependencies {
      $0.continuousClock = clock
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { return response("", status: 404, url: url) }
        return response(png, status: 200, url: url, type: "image/png")
      })
    } operation: {
      Task { try await ListPhotoFetcher().fetch([
        PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://cancel.example.test/kept.png"),
        PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://cancel.example.test/cancelled.png")
      ]) }
    }
    await recorder.waitForImageRequest()
    while (try await database.read({ db in try PlaceImage.where { $0.placeID.eq(placeIDs[0]) }.fetchAll(db).isEmpty })) {
      await Task.yield()
    }
    task.cancel()
    let summary = try await task.value

    #expect(summary.added == 1)
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/kept.png"])
    #expect(try await database.read { db in try PlaceImage.where { $0.placeID.eq(placeIDs[0]) }.fetchAll(db).count } == 1)
  }

  private func insertPlaces(_ names: [String]) async throws -> [UUID] {
    let household = Household(id: UUID())
    let places = names.map { Place(id: UUID(), householdID: household.id, name: $0, latitude: 40.7, longitude: -73.9) }
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in places { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    return places.map(\.id)
  }
}

private actor PhotoRequestRecorder {
  private(set) var urls: [URL] = []
  private var imageRequestWaiters: [CheckedContinuation<Void, Never>] = []

  func record(_ url: URL) {
    urls.append(url)
    guard url.path != "/robots.txt" else { return }
    imageRequestWaiters.forEach { $0.resume() }
    imageRequestWaiters.removeAll()
  }

  func waitForImageRequest() async {
    guard !urls.contains(where: { $0.path != "/robots.txt" }) else { return }
    await withCheckedContinuation { imageRequestWaiters.append($0) }
  }
}

private func response(_ data: Data, status: Int, url: URL, type: String? = nil) -> PictureFetchResponse {
  PictureFetchResponse(data: data, statusCode: status, effectiveURL: url, contentType: type)
}

private func response(_ text: String, status: Int, url: URL) -> PictureFetchResponse {
  response(Data(text.utf8), status: status, url: url, type: "text/plain")
}

private func response(_ text: String, status: Int, url: URL, type: String?) -> PictureFetchResponse {
  response(Data(text.utf8), status: status, url: url, type: type)
}

private func generatedPNG(width: Int = 16, height: Int = 16) throws -> Data {
  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  let image = context.makeImage()!
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
  return data as Data
}
