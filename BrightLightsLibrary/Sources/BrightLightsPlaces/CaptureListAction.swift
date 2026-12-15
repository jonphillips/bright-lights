import BrightLightsSchema
import Foundation

public enum CaptureListAction: Sendable, Equatable {
  case importList
  case update(PlaceList)

  public static func action(for pageURL: URL?, among lists: [PlaceList], entries: [PlaceListEntry] = []) -> Self {
    guard let pageURL, let list = PlaceListPages.list(for: pageURL.absoluteString, lists: lists, entries: entries) else {
      return .importList
    }
    return .update(list)
  }
}
