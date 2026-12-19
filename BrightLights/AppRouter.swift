import BrightLightsSchema
import Foundation
import Observation
import SwiftUI

enum ListsRoute: Hashable {
  case list(UUID)
  case severalLists
  case lens(UUID, startsInEditMode: Bool)
  case lensShelf(UUID, LensShelfRoute)
}

enum LensShelfRoute: Hashable { case shelf(UUID); case remainder }

/// App-level selection and cross-screen browser handoff.
@MainActor
@Observable
final class AppRouter {
  var selection: AppScreen? = .comingUp {
    willSet {
      guard isRegularWidth, selection != newValue else { return }
      if selection == .new { newPath.removeAll() }
      if selection == .lists { listsPath.removeAll() }
    }
  }
  var pendingPlaceID: UUID?
  var newPath: [Source.ID] = []
  var listsPath: [ListsRoute] = []
  var columnVisibility: NavigationSplitViewVisibility = .all
  var inspectorPresented = false
  private(set) var isRegularWidth = false
  private var hasSetInitialInspectorVisibility = false

  @ObservationIgnored private let browserModel: BrowserModel

  init(browserModel: BrowserModel) {
    self.browserModel = browserModel
  }

  func setRegularWidth(_ isRegularWidth: Bool) {
    guard self.isRegularWidth != isRegularWidth else { return }
    self.isRegularWidth = isRegularWidth
    if isRegularWidth {
      if !hasSetInitialInspectorVisibility {
        inspectorPresented = true
        hasSetInitialInspectorVisibility = true
      }
    } else {
      inspectorPresented = false
    }
  }

  func capture(_ source: Source) {
    selection = .capture
    showPageAtFullWidth()
    browserModel.open(source)
  }

  func capture(_ url: URL) {
    selection = .capture
    showPageAtFullWidth()
    browserModel.open(url)
  }

  func captureListPhotos(_ list: PlaceList) {
    guard let url = URL(string: list.pageURL) else { return }
    browserModel.armListPhotoRead(for: list)
    capture(url)
  }

  func selectSource(_ source: Source) {
    inspectorPresented = false
    capture(source)
  }

  func showScreeningPanel() {
    inspectorPresented = true
  }

  func openPlace(_ id: UUID) {
    pendingPlaceID = id
    selection = .places
  }

  func openList(_ id: PlaceList.ID) {
    selection = .lists
    guard listsPath != [.list(id)] else { return }
    listsPath = [.list(id)]
  }

  func openLens(_ id: UUID) {
    let route = ListsRoute.lens(id, startsInEditMode: false)
    selection = .lists
    guard listsPath != [route] else { return }
    listsPath = [route]
  }

  func pageDidNavigate(from oldURL: URL?, to newURL: URL?) {
    guard oldURL == nil, newURL != nil else { return }
    showPageAtFullWidth()
  }

  private func showPageAtFullWidth() {
    guard isRegularWidth else { return }
    columnVisibility = .detailOnly
  }
}
