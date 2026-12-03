import BrightLightsExtraction
import BrightLightsPlaces
import Dependencies
import DependenciesTestSupport
import Foundation
import CoreGraphics
import ImageIO
import PageImagesKit
import Testing

@Suite struct PlacePictureFinderTests {
  @Test func robotsDisallowStopsBeforeFetchingThePlacePage() async throws {
    let recorder = FetchRecorder()
    let failure = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        return response("User-agent: *\nDisallow: /branch", status: 200, url: url, type: "text/plain")
      })
    } operation: {
      await failureFor(websiteURL: "https://pictures-disallow.example.test/branch")
    }
    #expect(failure == .disallowed)
    #expect(await recorder.urls.map(\.path) == ["/robots.txt"])
  }

  @Test func missingRobotsAllowsHTTPSRetryAndEmptyPageHasNoPictures() async throws {
    let recorder = FetchRecorder()
    let failure = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        let isRobots = url.path == "/robots.txt"
        return response(isRobots ? "" : "<html><title>Sample</title></html>",
          status: isRobots ? 404 : 200, url: url, type: isRobots ? "text/plain" : "text/html")
      })
    } operation: {
      await failureFor(websiteURL: "http://pictures-empty.example.test/venue")
    }
    #expect(failure == .noPicture)
    #expect(await recorder.urls.map(\.absoluteString) == [
      "https://pictures-empty.example.test/robots.txt",
      "https://pictures-empty.example.test/venue",
    ])
  }

  @Test func anUnansweredRobotsRequestAllowsButIsAskedAgainNextTime() async throws {
    let recorder = FetchRecorder()
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { throw URLError(.notConnectedToInternet) }
        return response("<html></html>", status: 200, url: url, type: "text/html")
      })
    } operation: {
      let finder = PlacePictureFinder()
      _ = try? await finder.find(websiteURL: "https://pictures-offline-robots.example.test/venue")
      _ = try? await finder.find(websiteURL: "https://pictures-offline-robots.example.test/venue")
    }
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/venue", "/robots.txt", "/venue"])
  }

  @Test func robotsRateLimitIsReportedAsBlocked() async throws {
    let failure = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        response("", status: 429, url: url, type: nil)
      })
    } operation: {
      await failureFor(websiteURL: "https://pictures-rate-limit.example.test/venue")
    }
    #expect(failure == .blocked)
  }

  @Test func nonHTMLWebsitePageHasNoPictures() async throws {
    let failure = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        response("{}", status: url.path == "/robots.txt" ? 404 : 200, url: url,
          type: url.path == "/robots.txt" ? "text/plain" : "application/json")
      })
    } operation: {
      await failureFor(websiteURL: "https://pictures-json-page.example.test/restaurant")
    }
    #expect(failure == .noPicture)
  }

  @Test func goodCandidatesAreRankedAndOnlyTheBestLimitAreProcessed() async throws {
    let recorder = FetchRecorder()
    let low = try generatedPNG(color: (0.1, 0.2, 0.3))
    let middle = try generatedPNG(color: (0.3, 0.2, 0.1))
    let best = try generatedPNG(color: (0.8, 0.2, 0.1))
    let html = #"<meta property="og:image" content="https://cdn.example.test/logo.png"><img src="/one.jpg"><img src="/two.jpg"><img src="/three.jpg">"#
    let results = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        return switch url.path {
        case "/robots.txt": response("", status: 404, url: url, type: "text/plain")
        case "/restaurant": response(html, status: 200, url: url, type: "text/html")
        case "/one.jpg": PictureFetchResponse(data: low, statusCode: 200, effectiveURL: url, contentType: "image/jpeg")
        case "/two.jpg": PictureFetchResponse(data: middle, statusCode: 200, effectiveURL: url, contentType: "image/jpeg")
        default: PictureFetchResponse(data: best, statusCode: 200, effectiveURL: url, contentType: "image/jpeg")
        }
      })
      $0.imageRecommender = ImageRecommender { data in
        if data == best { return 0.99 }
        if data == middle { return 0.6 }
        return 0.1
      }
    } operation: {
      try await PlacePictureFinder().find(
        websiteURL: "https://pictures-ranked.example.test/restaurant", limit: 2
      )
    }
    #expect(results.map(\.imageURL.path) == ["/three.jpg", "/two.jpg"])
    #expect(await recorder.urls.map(\.path) == ["/robots.txt", "/restaurant", "/one.jpg", "/two.jpg", "/three.jpg"])
  }

  @Test func skipsExistingURLsAndFetchesAtMostEightCandidates() async throws {
    let recorder = FetchRecorder()
    let png = try generatedPNG()
    let imageTags = (1...12).map { #"<img src="/photo\#($0).jpg">"# }.joined()
    let html = "<html>\(imageTags)</html>"
    let results = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        return switch url.path {
        case "/robots.txt": response("", status: 404, url: url, type: "text/plain")
        case "/restaurant": response(html, status: 200, url: url, type: "text/html")
        default: PictureFetchResponse(data: png, statusCode: 200, effectiveURL: url, contentType: "image/png")
        }
      })
      $0.imageRecommender = ImageRecommender { _ in 0.5 }
    } operation: {
      try await PlacePictureFinder().find(
        websiteURL: "https://pictures-cap.example.test/restaurant",
        skipping: ["https://pictures-cap.example.test/photo1.jpg"], limit: 3
      )
    }
    #expect(results.count == 3)
    #expect(await recorder.urls.filter { $0.path.hasPrefix("/photo") }.count == 8)
    #expect(!(await recorder.urls).contains(URL(string: "https://pictures-cap.example.test/photo1.jpg")!))
  }

  @Test func failedImagesAreSkippedAndAllFailuresBecomeNoPicture() async throws {
    let png = try generatedPNG()
    let html = #"<img src="/missing.jpg"><img src="/large.jpg"><img src="/invalid.jpg"><img src="/small.jpg"><img src="/good.jpg">"#
    let results = try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        return switch url.path {
        case "/robots.txt": response("", status: 404, url: url, type: "text/plain")
        case "/restaurant": response(html, status: 200, url: url, type: "text/html")
        case "/missing.jpg": PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: nil)
        case "/large.jpg": throw PictureFetchError.tooLarge
        case "/invalid.jpg": PictureFetchResponse(data: Data("bad".utf8), statusCode: 200, effectiveURL: url, contentType: "image/jpeg")
        case "/small.jpg": PictureFetchResponse(data: try generatedPNG(width: 399, height: 300), statusCode: 200, effectiveURL: url, contentType: "image/png")
        default: PictureFetchResponse(data: png, statusCode: 200, effectiveURL: url, contentType: "image/png")
        }
      })
      $0.imageRecommender = ImageRecommender { _ in 0.5 }
    } operation: {
      try await PlacePictureFinder().find(websiteURL: "https://pictures-skip.example.test/restaurant")
    }
    #expect(results.map(\.imageURL.path) == ["/good.jpg"])

    let failure = await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        return switch url.path {
        case "/robots.txt": response("", status: 404, url: url, type: "text/plain")
        case "/restaurant": response(#"<img src="/invalid.jpg">"#, status: 200, url: url, type: "text/html")
        default: PictureFetchResponse(data: Data("bad".utf8), statusCode: 200, effectiveURL: url, contentType: "image/jpeg")
        }
      })
    } operation: {
      await failureFor(websiteURL: "https://pictures-none-usable.example.test/restaurant")
    }
    #expect(failure == .noPicture)
  }

  @Test func relativeCandidatesUseRedirectedPageURLAndRobotsRulesAreCached() async throws {
    let recorder = FetchRecorder()
    let png = try generatedPNG()
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" {
          return response("", status: 404, url: url, type: "text/plain")
        }
        if url.path == "/restaurant" {
          return PictureFetchResponse(data: Data(#"<meta property="og:image" content="../images/photo.jpg">"#.utf8),
            statusCode: 200, effectiveURL: URL(string: "https://pictures-redirected.example.test/pages/branch/page")!,
            contentType: "text/html")
        }
        return PictureFetchResponse(data: png, statusCode: 200, effectiveURL: url, contentType: "image/jpeg")
      })
      $0.imageRecommender = ImageRecommender { _ in 0.5 }
    } operation: {
      let finder = PlacePictureFinder()
      let first = try await finder.find(websiteURL: "https://pictures-redirected.example.test/restaurant")
      let second = try await finder.find(websiteURL: "https://pictures-redirected.example.test/restaurant")
      #expect(first.first?.imageURL.absoluteString == "https://pictures-redirected.example.test/pages/images/photo.jpg")
      #expect(second.first?.imageURL == first.first?.imageURL)
    }
    #expect(await recorder.urls.filter { $0.path == "/robots.txt" }.count == 1)
  }

  private func failureFor(websiteURL: String) async -> PlacePictureFinder.Failure? {
    do {
      _ = try await PlacePictureFinder().find(websiteURL: websiteURL)
      return nil
    } catch let failure as PlacePictureFinder.Failure {
      return failure
    } catch {
      return nil
    }
  }
}

private actor FetchRecorder {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}

private func response(_ text: String, status: Int, url: URL, type: String?) -> PictureFetchResponse {
  PictureFetchResponse(data: Data(text.utf8), statusCode: status, effectiveURL: url, contentType: type)
}

private func generatedPNG(
  width: Int = 640, height: Int = 480, color: (CGFloat, CGFloat, CGFloat) = (0.2, 0.4, 0.8)
) throws -> Data {
  let space = CGColorSpaceCreateDeviceRGB()
  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
    bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  let image = context.makeImage()!
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
  return data as Data
}
