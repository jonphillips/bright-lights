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
    let rawLines = raw.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let lines = rawLines.first?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("```") == true
      ? Array(rawLines.dropFirst().dropLast()) : rawLines
    let firstLine = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines)
    let jsonLines = firstLine?.hasPrefix("BL-") == true ? Array(lines.dropFirst()) : lines
    let json = jsonLines.joined(separator: "\n")
    let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    let firstPlace = (object?["places"] as? [[String: Any]])?.first
    let refreshShape = firstPlace?["ref"] != nil && firstPlace?["name"] != nil
    if firstLine == "BL-REFRESH v1" || (firstLine?.hasPrefix("BL-") != true && refreshShape) {
      let normalized = firstLine.map { $0.hasPrefix("BL-") ? "\($0)\n\(json)" : json } ?? json
      return ChatReviewRequest(refresh: try BLRefreshContract.decode(raw), fileURL: nil, sourceText: normalized)
    }
    return ChatReviewRequest(places: try BLPlacesContract.decodePaste(raw), fileURL: nil)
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
            Button { review = ChatReviewRequest(places: contract, fileURL: url) } label: {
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
            let receipt = RefreshReceiptFile.receipt(in: item.text)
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
        case let .places(contract): ListImportReviewView(chatContract: contract, fileURL: request.fileURL, onChatClaim: claim)
        case let .refresh(contract): RefreshReviewView(contract: contract, fileURL: request.fileURL,
          onClaim: claim, sourceText: request.sourceText, onSavePasteReceipt: { text, snapshot in
            try await model.savePastedRefresh(text, snapshot: snapshot)
          })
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

  private func undo(_ item: ChatInboxRecentRefresh, receipt: RefreshReceiptFile.Receipt) {
    Task {
      guard await refreshModel.undo(receipt.snapshot) else {
        errorMessage = refreshModel.errorMessage
        return
      }
      do {
        try RefreshReceiptFile.markUndone(at: item.fileURL)
        await model.refreshRecent()
        if let result = refreshModel.undoResult, result.skipped > 0 {
          errorMessage = "\(result.skipped) changed since, kept."
        }
      } catch { errorMessage = error.localizedDescription }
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
