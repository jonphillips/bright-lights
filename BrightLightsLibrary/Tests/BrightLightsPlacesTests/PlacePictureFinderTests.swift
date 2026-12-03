import BrightLightsExtraction
import BrightLightsPlaces
import Dependencies
import DependenciesTestSupport
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Testing

@Suite struct PlacePictureFinderTests {
  @Test func robotsDisallowStopsBeforeFetchingThePlacePage() async throws {
    let recorder = FetchRecorder()
    let result = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        return PictureFetchResponse(data: Data("User-agent: *\nDisallow: /branch".utf8), statusCode: 200,
          effectiveURL: url, contentType: "text/plain")
      })
    } operation: {
      do {
        _ = try await PlacePictureFinder().find(websiteURL: "https://pictures-disallow.example.test/branch")
        return nil as PlacePictureFinder.Failure?
      } catch let failure as PlacePictureFinder.Failure { return failure }
      catch { return nil }
    }
    #expect(result == .disallowed)
    #expect(await recorder.urls.map(\.path) == ["/robots.txt"])
  }

  @Test func missingRobotsAllowsHTTPSRetryAndStopsWithoutPreview() async throws {
    let recorder = FetchRecorder()
    let result = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        let isRobots = url.path == "/robots.txt"
        return PictureFetchResponse(data: Data((isRobots ? "" : "<html><title>Sample</title></html>").utf8),
          statusCode: isRobots ? 404 : 200, effectiveURL: url,
          contentType: isRobots ? "text/plain" : "text/html; charset=utf-8")
      })
    } operation: {
      do {
        _ = try await PlacePictureFinder().find(websiteURL: "http://pictures-missing-robots.example.test/venue")
        return nil as PlacePictureFinder.Failure?
      } catch let failure as PlacePictureFinder.Failure { return failure }
      catch { return nil }
    }
    #expect(result == .noPicture)
    #expect(await recorder.urls.map(\.absoluteString) == [
      "https://pictures-missing-robots.example.test/robots.txt",
      "https://pictures-missing-robots.example.test/venue"
    ])
  }

  @Test func anUnansweredRobotsRequestAllowsButIsAskedAgainNextTime() async throws {
    let recorder = FetchRecorder()
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { throw URLError(.notConnectedToInternet) }
        return PictureFetchResponse(data: Data("<html></html>".utf8), statusCode: 200, effectiveURL: url,
          contentType: "text/html")
      })
    } operation: {
      let finder = PlacePictureFinder()
      _ = try? await finder.find(websiteURL: "https://pictures-offline-robots.example.test/venue")
      _ = try? await finder.find(websiteURL: "https://pictures-offline-robots.example.test/venue")
    }
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/venue", "/robots.txt", "/venue"])
  }

  @Test func robotsRateLimitIsReportedAsBlocked() async throws {
    let result = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        PictureFetchResponse(data: Data(), statusCode: 429, effectiveURL: url, contentType: nil)
      })
    } operation: {
      do {
        _ = try await PlacePictureFinder().find(websiteURL: "https://pictures-rate-limit.example.test/venue")
        return nil as PlacePictureFinder.Failure?
      } catch let failure as PlacePictureFinder.Failure { return failure }
      catch { return nil }
    }
    #expect(result == .blocked)
  }

  @Test func nonHTMLWebsitePageHasNoPicture() async throws {
    let result = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        PictureFetchResponse(data: Data("{}".utf8), statusCode: 200, effectiveURL: url,
          contentType: url.path == "/robots.txt" ? "text/plain" : "application/json")
      })
    } operation: {
      do {
        _ = try await PlacePictureFinder().find(websiteURL: "https://pictures-json-page.example.test/restaurant")
        return nil as PlacePictureFinder.Failure?
      } catch let failure as PlacePictureFinder.Failure { return failure }
      catch { return nil }
    }
    #expect(result == .noPicture)
  }

  @Test func relativePreviewUsesRedirectedPageURL() async throws {
    let recorder = FetchRecorder()
    let result = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" {
          return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: "text/plain")
        }
        if url.path == "/restaurant" {
          let html = #"<meta property="og:image" content="../images/photo.jpg">"#
          return PictureFetchResponse(data: Data(html.utf8), statusCode: 200,
            effectiveURL: URL(string: "https://pictures-redirected.example.test/menus/branch/page")!,
            contentType: "text/html")
        }
        return PictureFetchResponse(data: Data("bad image".utf8), statusCode: 200,
          effectiveURL: url, contentType: "image/jpeg")
      })
    } operation: {
      do {
        _ = try await PlacePictureFinder().find(websiteURL: "https://pictures-redirected.example.test/restaurant")
        return nil as PlacePictureFinder.Failure?
      } catch let failure as PlacePictureFinder.Failure { return failure }
      catch { return nil }
    }
    #expect(result == .notAPicture)
    #expect(await recorder.urls.last?.absoluteString == "https://pictures-redirected.example.test/menus/images/photo.jpg")
  }

  @Test func successfulFindMakesThreeRequestsAndCachesRobotsRules() async throws {
    let recorder = FetchRecorder()
    let png = try generatedPNG()
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        switch url.path {
        case "/robots.txt":
          return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: "text/plain")
        case "/restaurant":
          let html = #"<meta property="og:image" content="https://cdn.example.test/photo.png">"#
          return PictureFetchResponse(data: Data(html.utf8), statusCode: 200, effectiveURL: url, contentType: "text/html")
        default:
          return PictureFetchResponse(data: png, statusCode: 200, effectiveURL: url, contentType: "image/png")
        }
      })
    } operation: {
      let finder = PlacePictureFinder()
      let first = try await finder.find(websiteURL: "https://pictures-success.example.test/restaurant")
      let second = try await finder.find(websiteURL: "https://pictures-success.example.test/restaurant")
      #expect(first.image == second.image)
      #expect(first.imageURL.absoluteString == "https://cdn.example.test/photo.png")
    }
    #expect(await recorder.urls.count == 5)
    #expect(await recorder.urls.filter { $0.path == "/robots.txt" }.count == 1)
  }

  @Test func oversizedAndUndecodableImagesHaveDistinctFailures() async throws {
    let oversized = await failureForImage(Data(repeating: 0, count: 11 * 1024 * 1024), host: "pictures-large.example.test")
    let invalid = await failureForImage(Data("not an image".utf8), host: "pictures-invalid.example.test")
    #expect(oversized == .tooLarge)
    #expect(invalid == .notAPicture)
  }

  private func failureForImage(_ data: Data, host: String) async -> PlacePictureFinder.Failure? {
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, maxBytes in
        switch url.path {
        case "/robots.txt":
          return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: nil)
        case "/restaurant":
          let html = #"<meta property="og:image" content="https://cdn.example.test/photo.png">"#
          return PictureFetchResponse(data: Data(html.utf8), statusCode: 200, effectiveURL: url, contentType: "text/html")
        default:
          if let maxBytes, data.count > maxBytes { throw PictureFetchError.tooLarge }
          return PictureFetchResponse(data: data, statusCode: 200, effectiveURL: url, contentType: "image/png")
        }
      })
    } operation: {
      do {
        _ = try await PlacePictureFinder().find(websiteURL: "https://\(host)/restaurant")
        return nil as PlacePictureFinder.Failure?
      } catch let failure as PlacePictureFinder.Failure { return failure }
      catch { return nil }
    }
  }
}

private actor FetchRecorder {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}

private func generatedPNG() throws -> Data {
  let space = CGColorSpaceCreateDeviceRGB()
  let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
  let image = context.makeImage()!
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
  return data as Data
}
