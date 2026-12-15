import BrightLightsPlaces
import ChatAccessKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct ChatReviewRequest: Identifiable {
  enum Content {
    case places(BLPlacesContract)
    case refresh(BLRefreshContract)
  }
  let id = UUID()
  let content: Content
  let fileURL: URL?
  let sourceText: String?

  init(places: BLPlacesContract, fileURL: URL?) { content = .places(places); self.fileURL = fileURL; sourceText = nil }
  init(refresh: BLRefreshContract, fileURL: URL?, sourceText: String? = nil) {
    content = .refresh(refresh); self.fileURL = fileURL; self.sourceText = sourceText
  }

  static func decodePaste(_ raw: String) throws -> Self {
    switch try ChatPaste.decode(raw) {
    case let .refresh(contract):
      return ChatReviewRequest(refresh: contract, fileURL: nil, sourceText: BLPlacesContract.unfenced(raw))
    case let .places(contract):
      return ChatReviewRequest(places: contract, fileURL: nil)
    }
  }
}

struct ChatInboxListView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var review: ChatReviewRequest?
  @State private var errorMessage: String?
  @State private var refreshModel = PlaceRefreshReviewModel()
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
            Button { model.matching.prioritize(url); review = ChatReviewRequest(places: contract, fileURL: url) } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(contract.title).font(.headline)
                Text("\(contract.places.count) places · \(staged.formatted(date: .abbreviated, time: .shortened))")
                  .font(.caption).foregroundStyle(.secondary)
                if let progress = model.matching.progress[url] {
                  Text(MatchingProgress.short(done: progress.done, total: progress.total,
                    toCheck: progress.results.values.filter { result in
                      switch result.match { case .uncertain, .notFound, .searchFailed: true; default: false }
                    }.count)).font(.caption).foregroundStyle(.secondary)
                }
                if let note = contract.note { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button("Dismiss") { claim(url) }.font(.caption)
          }
        case let .refresh(contract, staged, url):
          VStack(alignment: .leading, spacing: 8) {
            Button { review = ChatReviewRequest(refresh: contract, fileURL: url) } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text("Refresh · \(contract.places.count) places").font(.headline)
                Text(staged.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
              }.frame(maxWidth: .infinity, alignment: .leading)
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
      if !model.recentRefreshes.isEmpty {
        Section("Recent") {
          ForEach(model.recentRefreshes) { item in
            let contract = try? BLRefreshContract.decode(item.text)
            let receipt = item.receipt
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text("Refresh · \(contract?.places.count ?? 0) places").font(.headline)
                Text(item.modifiedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                if receipt?.isUndone == true { Text("Undone").font(.caption).foregroundStyle(.secondary) }
                else if receipt == nil { Text("Dismissed").font(.caption).foregroundStyle(.secondary) }
              }
              Spacer()
              if let receipt, !receipt.isUndone {
                Button("Undo") { undo(item, receipt: receipt) }.disabled(refreshModel.isApplying)
              }
            }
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
        switch request.content {
        case let .places(contract): ListImportReviewView(chatContract: contract, fileURL: request.fileURL,
          matching: model.matching, onChatClaim: claim)
        case let .refresh(contract): RefreshReviewView(contract: contract, fileURL: request.fileURL,
          onClaim: claim, sourceText: request.sourceText, onAccepted: { await model.refreshRecent() })
        }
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

  private func undo(_ item: ChatInboxRecentRefresh, receipt: RefreshReceipt) {
    Task {
      guard await refreshModel.undo(receipt, at: item.fileURL) else {
        errorMessage = refreshModel.errorMessage
        return
      }
      await model.refreshRecent()
      if let result = refreshModel.undoResult, result.skipped > 0 {
        errorMessage = "\(result.skipped) changed since, kept."
      }
    }
  }

  private func paste() {
#if os(iOS)
    let text = UIPasteboard.general.string
#else
    let text = NSPasteboard.general.string(forType: .string)
#endif
    guard let text else { errorMessage = "The clipboard has no text."; return }
    do { review = try ChatReviewRequest.decodePaste(text) }
    catch { errorMessage = error.localizedDescription }
  }
}
