import BrightLightsSchema
import Dependencies
import SQLiteData
import SwiftUI
import UIKit

final class ShareViewController: UIViewController {
  @MainActor private static var didBootstrap = false

  override func viewDidLoad() {
    super.viewDidLoad()
    NotificationCenter.default.post(name: Database.resumeNotification, object: nil)
    let bootstrapError: String?
    if !Self.didBootstrap {
      do {
        try prepareDependencies { try $0.bootstrapBrightLightsDatabase() }
        Self.didBootstrap = true
        bootstrapError = nil
      } catch {
        bootstrapError = error.localizedDescription
      }
    } else {
      bootstrapError = nil
    }
    let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
      .flatMap { $0.attachments ?? [] }
    let model = ShareModel(error: bootstrapError)
    let host = UIHostingController(rootView: ShareConfirmView(model: model, providers: providers) { [weak self] in
      self?.finish()
    })
    addChild(host)
    host.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(host.view)
    NSLayoutConstraint.activate([
      host.view.topAnchor.constraint(equalTo: view.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
    host.didMove(toParent: self)
  }

  private func finish() {
    NotificationCenter.default.post(name: Database.suspendNotification, object: nil)
    extensionContext?.completeRequest(returningItems: nil)
  }
}
