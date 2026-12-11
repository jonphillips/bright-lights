import Dependencies
import BrightLightsSchema
import Foundation
import Observation
import SQLiteData

@MainActor
@Observable
final class SourceFixesModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var now

  var errorMessage: String?
  var confirmationMessage: String?

  func setStartPage(_ url: String, for source: Source) {
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update { $0.startPageURL = #bind(url) }.execute(db)
        }
        confirmationMessage = "Start page set for \(source.name)"
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func resetStartPage(for source: Source) {
    confirmationMessage = nil
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update { $0.startPageURL = #bind(nil as String?) }.execute(db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func updateCapturePages(_ pages: [CapturePage], for source: Source) {
    let encoded = CapturePage.encode(pages)
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update { $0.capturePages = #bind(encoded) }.execute(db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func addCapturePage(url: URL, pageTitle: String, to source: Source) {
    var cleaned = URLComponents(url: url, resolvingAgainstBaseURL: false)
    cleaned?.fragment = nil
    guard let cleanedURL = cleaned?.url else { return }
    let page = CapturePage(title: CapturePage.title(from: pageTitle, url: cleanedURL), url: cleanedURL.absoluteString)
    let pages = CapturePage.adding(page, to: source.capturePageList)
    guard pages != source.capturePageList else { return }
    let encoded = CapturePage.encode(pages)
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update { $0.capturePages = #bind(encoded) }.execute(db)
        }
        confirmationMessage = "Added to \(source.name) · \(pages.count) pages"
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func clearConfirmation() {
    confirmationMessage = nil
  }

  func flag(_ source: Source, note: String) {
    let note = String(note.prefix(200))
    let flaggedAt = now
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update {
            $0.flaggedAt = #bind(flaggedAt)
            $0.flagNote = #bind(note.isEmpty ? nil : note)
          }.execute(db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func unflag(_ source: Source) {
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update {
            $0.flaggedAt = #bind(nil as Date?)
            $0.flagNote = #bind(nil as String?)
          }.execute(db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }
}
