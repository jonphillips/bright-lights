import Dependencies
import Foundation

public struct PictureFetchResponse: Sendable {
  public var data: Data
  public var statusCode: Int
  public var effectiveURL: URL
  public var contentType: String?

  public init(data: Data, statusCode: Int, effectiveURL: URL, contentType: String?) {
    self.data = data; self.statusCode = statusCode; self.effectiveURL = effectiveURL; self.contentType = contentType
  }
}

public struct PictureFetchClient: Sendable {
  public var fetch: @Sendable (URL, Int?) async throws -> PictureFetchResponse

  public init(fetch: @escaping @Sendable (URL, Int?) async throws -> PictureFetchResponse) { self.fetch = fetch }

  public static let live: Self = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 15
    configuration.timeoutIntervalForResource = 15
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.httpCookieAcceptPolicy = .never
    let session = URLSession(configuration: configuration)
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    let userAgent = "BrightLights/\(version) (personal, non-commercial)"
    return Self(fetch: { url, maxBytes in
      var request = URLRequest(url: url)
      request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
      if let maxBytes {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, let finalURL = http.url else {
          throw URLError(.badServerResponse)
        }
        if http.statusCode == 403 || http.statusCode == 429 {
          return PictureFetchResponse(data: Data(), statusCode: http.statusCode, effectiveURL: finalURL,
            contentType: http.value(forHTTPHeaderField: "Content-Type"))
        }
        if http.expectedContentLength > Int64(maxBytes) { throw PictureFetchError.tooLarge }
        var data = Data()
        for try await byte in bytes {
          data.append(byte)
          if data.count > maxBytes { throw PictureFetchError.tooLarge }
        }
        return PictureFetchResponse(data: data, statusCode: http.statusCode, effectiveURL: finalURL,
          contentType: http.value(forHTTPHeaderField: "Content-Type"))
      }
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse, let finalURL = http.url else {
        throw URLError(.badServerResponse)
      }
      return PictureFetchResponse(data: data, statusCode: http.statusCode, effectiveURL: finalURL,
        contentType: http.value(forHTTPHeaderField: "Content-Type"))
    })
  }()
}

extension PictureFetchClient: DependencyKey {
  public static var liveValue: Self { .live }
  public static var testValue: Self { Self(fetch: { _, _ in throw URLError(.unsupportedURL) }) }
}

public enum PictureFetchError: Error, Sendable {
  case tooLarge
}

public extension DependencyValues {
  var pictureFetchClient: PictureFetchClient {
    get { self[PictureFetchClient.self] }
    set { self[PictureFetchClient.self] = newValue }
  }
}
