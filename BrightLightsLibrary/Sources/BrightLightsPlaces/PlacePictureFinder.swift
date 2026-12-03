import BrightLightsExtraction
import Dependencies
import Foundation
import ImagingKit

private actor PictureRobotsCache {
  static let shared = PictureRobotsCache()
  private var values: [String: RobotsRules] = [:]
  func get(_ host: String) -> RobotsRules? { values[host] }
  func set(_ value: RobotsRules, for host: String) { values[host] = value }
}

public struct PlacePictureFinder: Sendable {
  public enum Failure: Error, LocalizedError, Equatable, Sendable {
    case noWebsite, disallowed, blocked, unreachable, noPicture, tooLarge, notAPicture
    public var errorDescription: String? {
      switch self {
      case .noWebsite: "This place has no website."
      case .disallowed: "The website does not allow this page to be checked."
      case .blocked: "The website blocked the request. Try again later."
      case .unreachable: "The website could not be reached."
      case .noPicture: "No preview picture was found on the website."
      case .tooLarge: "The picture is too large to add."
      case .notAPicture: "The website preview could not be read as a picture."
      }
    }
  }

  public struct Result: Sendable, Equatable {
    public var image: ProcessedImage
    public var imageURL: URL
  }

  @Dependency(\.pictureFetchClient) private var client
  public init() {}

  public func find(websiteURL rawURL: String?) async throws -> Result {
    guard let rawURL, let storedURL = URL(string: rawURL), let host = storedURL.host,
      ["http", "https"].contains(storedURL.scheme?.lowercased() ?? "") else { throw Failure.noWebsite }
    let pageURL = upgraded(storedURL)
    do {
      var rules = await PictureRobotsCache.shared.get(host)
      if rules == nil {
        var components = URLComponents(url: pageURL, resolvingAgainstBaseURL: false)!
        components.path = "/robots.txt"
        components.query = nil
        let response = try? await client.fetch(components.url!, nil)
        if response?.statusCode == 403 || response?.statusCode == 429 { throw Failure.blocked }
        let text = response.flatMap { $0.statusCode == 200 ? String(decoding: $0.data, as: UTF8.self) : nil } ?? ""
        rules = RobotsRules(text: text)
        // A robots.txt that didn't answer allows this find, but isn't remembered: the next find asks again.
        if response != nil { await PictureRobotsCache.shared.set(rules!, for: host) }
      }
      guard rules!.allows(pageURL) else { throw Failure.disallowed }
      let page = try await client.fetch(pageURL, nil)
      if page.statusCode == 429 || page.statusCode == 403 { throw Failure.blocked }
      guard (200..<300).contains(page.statusCode), page.contentType?.lowercased().contains("text/html") == true,
        let imageURL = PreviewImageReader.imageURL(in: String(decoding: page.data, as: UTF8.self),
          pageURL: page.effectiveURL) else { throw Failure.noPicture }
      let image: PictureFetchResponse
      do {
        image = try await client.fetch(imageURL, 10 * 1024 * 1024)
      } catch PictureFetchError.tooLarge {
        throw Failure.tooLarge
      }
      if image.statusCode == 403 || image.statusCode == 429 { throw Failure.blocked }
      guard (200..<300).contains(image.statusCode) else { throw Failure.unreachable }
      guard image.data.count <= 10 * 1024 * 1024 else { throw Failure.tooLarge }
      guard let processed = await Task.detached(priority: .userInitiated, operation: {
        ImageProcessing.process(image.data)
      }).value else { throw Failure.notAPicture }
      return Result(image: processed, imageURL: imageURL)
    } catch let failure as Failure {
      throw failure
    } catch {
      throw Failure.unreachable
    }
  }

  private func upgraded(_ url: URL) -> URL {
    guard url.scheme?.lowercased() == "http", var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
    components.scheme = "https"
    return components.url ?? url
  }
}
