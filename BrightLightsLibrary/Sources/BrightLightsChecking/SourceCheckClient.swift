import Dependencies
import Foundation
import WebExtractorKit

public struct FetchedPage: Sendable, Equatable {
  public var document: String
  public var statusCode: Int
  public var effectiveURL: URL
  public var contentType: String?
  public var scriptResult: String?

  public init(document: String, statusCode: Int, effectiveURL: URL, contentType: String? = nil, scriptResult: String? = nil) {
    self.document = document
    self.statusCode = statusCode
    self.effectiveURL = effectiveURL
    self.contentType = contentType
    self.scriptResult = scriptResult
  }
}

public struct SourceCheckClient: Sendable {
  public var fetch: @Sendable (URL, Bool) async throws -> FetchedPage
  public var fetchWithScript: @Sendable (URL, String) async throws -> FetchedPage
  public var wait: @Sendable (Duration) async throws -> Void

  public init(
    fetch: @escaping @Sendable (URL, Bool) async throws -> FetchedPage,
    fetchWithScript: (@Sendable (URL, String) async throws -> FetchedPage)? = nil,
    wait: @escaping @Sendable (Duration) async throws -> Void
  ) {
    self.fetch = fetch
    self.fetchWithScript = fetchWithScript ?? { url, _ in try await fetch(url, true) }
    self.wait = wait
  }

  public static let live = makeLive()

  private static func makeLive() -> SourceCheckClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.httpCookieAcceptPolicy = .never
    let session = URLSession(configuration: configuration)
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    let userAgent = "BrightLights/\(version) (personal, non-commercial)"
    return SourceCheckClient(
      fetch: { url, rendered in
        if rendered {
          return try await renderedPage(url, userAgent: userAgent, script: nil)
        }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, let finalURL = http.url else {
          throw SourceCheckError.fetchFailed("not an HTTP response")
        }
        return FetchedPage(
          document: String(decoding: data, as: UTF8.self), statusCode: http.statusCode,
          effectiveURL: finalURL, contentType: http.value(forHTTPHeaderField: "Content-Type")
        )
      },
      fetchWithScript: { url, script in
        try await renderedPage(url, userAgent: userAgent, script: script)
      },
      wait: { try await Task.sleep(for: $0) }
    )
  }

  private static func renderedPage(_ url: URL, userAgent: String, script: String?) async throws -> FetchedPage {
    guard let document = await RenderedDOMFetcher.renderedDocument(
      of: url, options: .init(userAgent: userAgent, afterLoadScript: script)
    ) else { throw SourceCheckError.fetchFailed("rendered page could not be loaded") }
    return FetchedPage(document: document.html, statusCode: document.statusCode ?? 200,
      effectiveURL: document.effectiveURL, contentType: "text/html", scriptResult: document.scriptResult)
  }
}

extension SourceCheckClient: DependencyKey {
  public static let liveValue = SourceCheckClient.live
  public static let testValue = SourceCheckClient(
    fetch: { _, _ in throw SourceCheckError.fetchFailed("No test fetch configured") },
    wait: { _ in }
  )
}

extension DependencyValues {
  public var sourceCheckClient: SourceCheckClient {
    get { self[SourceCheckClient.self] }
    set { self[SourceCheckClient.self] = newValue }
  }
}

public enum SourceCheckError: Error, LocalizedError, Sendable {
  case fetchFailed(String)
  case disallowed(URL)
  case challenge(String)
  case noModelKey
  case noListings(previousCount: Int? = nil)

  public var errorDescription: String? {
    switch self {
    case let .fetchFailed(note), let .challenge(note): note
    case let .disallowed(url): "robots.txt disallows \(url.path)"
    case .noModelKey: "no model key"
    case let .noListings(previousCount):
      previousCount.map { "returned no listings (was \($0))" } ?? "returned no listings"
    }
  }
}
