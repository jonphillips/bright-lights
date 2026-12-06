import BrightLightsSchema
import Foundation

public enum CaptureListAction: Sendable, Equatable {
  case importList
  case update(PlaceList)

  public static func action(for pageURL: URL?, among lists: [PlaceList]) -> Self {
    guard let pageURL else { return .importList }
    let canonicalURL = PlaceListPageIdentity.canonical(pageURL.absoluteString)
    guard let list = lists.first(where: { PlaceListPageIdentity.canonical($0.pageURL) == canonicalURL }) else {
      return .importList
    }
    return .update(list)
  }
}
