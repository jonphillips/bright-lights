import BrightLightsSchema
import Foundation
import Observation
import SwiftUI

/// App-level selection and cross-screen browser handoff.
@MainActor
@Observable
final class AppRouter {
  var selection: AppScreen? = .comingUp
  var columnVisibility: NavigationSplitViewVisibility = .all
  private(set) var isRegularWidth = false

  @ObservationIgnored private let browserModel: BrowserModel

  init(browserModel: BrowserModel) {
    self.browserModel = browserModel
  }

  func setRegularWidth(_ isRegularWidth: Bool) {
    self.isRegularWidth = isRegularWidth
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

  func pageDidNavigate(to url: URL?) {
    guard url != nil else { return }
    showPageAtFullWidth()
  }

  private func showPageAtFullWidth() {
    guard isRegularWidth else { return }
    columnVisibility = .detailOnly
  }
}
