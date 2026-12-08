import BrightLightsPlaces
import ChatAccessKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct ChatReviewRequest: Identifiable {
  let id = UUID()
  let contract: BLPlacesContract
  let fileURL: URL?
}

struct ChatInboxListView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var review: ChatReviewRequest?
  @State private var errorMessage: String?
  let model: ChatInboxModel

  var body: some View {
    List {
      if let message = model.message {
        ContentUnavailableView("From Chat unavailable", systemImage: "icloud.slash", description: Text(message))
      } else if model.entries.isEmpty {
        ContentUnavailableView("No staged sets", systemImage: "bubble.left.and.text.bubble.right",
          description: Text("Sets staged by a chat will appear here."))
      }
      ForEach(model.entries) { entry in
        switch entry {
        case let .places(contract, staged, url):
          VStack(alignment: .leading, spacing: 8) {
            Button { review = ChatReviewRequest(contract: contract, fileURL: url) } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(contract.title).font(.headline)
                Text("\(contract.places.count) places · \(staged.formatted(date: .abbreviated, time: .shortened))")
                  .font(.caption).foregroundStyle(.secondary)
                if let note = contract.note { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button("Dismiss") { claim(url) }.font(.caption)
          }
        case let .unreadable(url, reason):
          VStack(alignment: .leading, spacing: 6) {
            Label("Unreadable chat set", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(reason).font(.caption).foregroundStyle(.secondary)
            Button("Dismiss") { claim(url) }.font(.caption)
          }
        }
      }
    }
    .navigationTitle("From Chat")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
      ToolbarItem(placement: .primaryAction) { Button("Paste", systemImage: "doc.on.clipboard") { paste() } }
    }
    .task { await model.prepare() }
    .sheet(item: $review) { request in
      NavigationStack {
        ListImportReviewView(chatRequest: request, onChatClaim: claim)
      }
    }
    .alert("From Chat", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private func claim(_ url: URL) {
    Task {
      do { try await model.claim(url) }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func paste() {
#if os(iOS)
    let text = UIPasteboard.general.string
#else
    let text = NSPasteboard.general.string(forType: .string)
#endif
    guard let text else { errorMessage = "The clipboard has no text."; return }
    do { review = ChatReviewRequest(contract: try BLPlacesContract.decodePaste(text), fileURL: nil) }
    catch { errorMessage = error.localizedDescription }
  }
}
