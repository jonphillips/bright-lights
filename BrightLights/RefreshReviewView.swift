import BrightLightsPlaces
import BrightLightsSchema
import SQLiteData
import SwiftUI

struct RefreshReviewView: View {
  @Environment(\.dismiss) private var dismiss
  @FetchAll(Place.order(by: \.name)) private var places: [Place]
  @State private var model = PlaceRefreshReviewModel()
  @State private var enabled = Set<String>()
  @State private var initialized = false
  @State private var selectedLine: RefreshDiff.Line?
  @State private var showingDeclined = false
  @State private var receiptError: String?
  let contract: BLRefreshContract
  let fileURL: URL?
  let onClaim: (URL) -> Void
  var sourceText: String? = nil
  var onSavePasteReceipt: ((String, PlaceRefreshOperations.UndoSnapshot) async throws -> Void)? = nil

  private var diff: RefreshDiff { RefreshDiff.make(contract, current: places, now: .now) }
  private var activeLines: [RefreshDiff.Line] { diff.places.flatMap(\.lines).filter { $0.kind != .declinedBefore } }
  private var flags: Int { activeLines.filter { if case .flag = $0.kind { true } else { false } }.count }
  private var changes: Int { activeLines.filter { $0.kind == .change }.count }
  private var additions: Int { activeLines.filter { $0.kind == .addition }.count }
  private var confirmed: Int { diff.places.filter(\.confirmed).count }
  private var enabledCount: Int { enabled.count }

  var body: some View {
    List {
      Section {
        Text("\(contract.places.count) places · \(additions) new facts · \(changes) changes · \(flags) flags · \(confirmed) unchanged")
          .font(.subheadline).foregroundStyle(.secondary)
      }
      reviewSection("Flags")
      reviewSection("Changes")
      reviewSection("New facts")
      let declinedPlaces = diff.places.filter { $0.lines.contains(where: { $0.kind == .declinedBefore }) }
      if !declinedPlaces.isEmpty {
        Section {
          DisclosureGroup("Declined before · \(declinedPlaces.count) places", isExpanded: $showingDeclined) {
            ForEach(declinedPlaces) { placeDiff in placeRow(placeDiff, showing: { $0.kind == .declinedBefore }) }
          }
        }
      }
      let onlyConfirmed = diff.places.filter { $0.confirmed && $0.lines.isEmpty }
      if !onlyConfirmed.isEmpty {
        Section {
          DisclosureGroup("\(onlyConfirmed.count) places confirmed, nothing new") {
            ForEach(onlyConfirmed) { Text($0.place.name).font(.subheadline) }
          }
        }
      }
    }
    .navigationTitle("Review refresh")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Dismiss", role: .cancel) { claimAndClose() } }
      ToolbarItem(placement: .primaryAction) {
        Button(enabledCount == 0 && confirmed > 0 ? "Confirm \(confirmed)" : "Accept \(enabledCount)") { accept() }
          .disabled(model.isApplying)
      }
    }
    .task { initializeToggles() }
    .sheet(item: $selectedLine) { line in
      NavigationStack {
        List {
          if !line.details.isEmpty { Section("Hours by day") { ForEach(line.details, id: \.self) { Text($0) } } }
          if let quote = line.quote { Section("Quote") { Text(quote) } }
      Section("Source") {
            Link(line.sourceURL, destination: URL(string: line.sourceURL) ?? URL(fileURLWithPath: "/"))
            Text(line.sourceHost).font(.caption).foregroundStyle(.secondary)
          }
        }
        .navigationTitle(line.field.label)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { selectedLine = nil } } }
      }
    }
    .alert("Refresh", isPresented: Binding(get: { model.errorMessage != nil || receiptError != nil }, set: { if !$0 { model.clearError(); receiptError = nil } })) {
      Button("OK", role: .cancel) { model.clearError(); receiptError = nil }
    } message: { Text(receiptError ?? model.errorMessage ?? "") }
  }

  @ViewBuilder private func reviewSection(_ title: String) -> some View {
    let rows = diff.places.filter { category(for: $0) == title }
    if !rows.isEmpty {
      Section(title) { ForEach(rows) { placeRow($0, showing: { $0.kind != .declinedBefore }) } }
    }
  }

  private func category(for place: RefreshDiff.PlaceDiff) -> String? {
    if place.lines.contains(where: { if case .flag = $0.kind { true } else { false } }) { return "Flags" }
    if place.lines.contains(where: { $0.kind == .change }) { return "Changes" }
    if place.lines.contains(where: { $0.kind == .addition }) { return "New facts" }
    return nil
  }

  private func placeRow(_ placeDiff: RefreshDiff.PlaceDiff, showing: @escaping (RefreshDiff.Line) -> Bool) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(placeDiff.place.name).font(.headline)
        Spacer()
        Toggle("All lines for \(placeDiff.place.name)", isOn: Binding(
          get: { placeDiff.lines.filter(showing).allSatisfy { enabled.contains($0.id) } },
          set: { isOn in
            for line in placeDiff.lines where showing(line) {
              if isOn { enabled.insert(line.id) } else { enabled.remove(line.id) }
            }
          }
        )).labelsHidden()
      }
      ForEach(placeDiff.lines.filter(showing)) { line in
        HStack(alignment: .top, spacing: 8) {
          Button { selectedLine = line } label: {
            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 5) {
                if let oldValue = line.oldValue { Text(oldValue).strikethrough().foregroundStyle(.secondary) }
                Text("\(line.field.label): \(line.newValue)")
              }.font(.subheadline)
              Text(line.sourceHost).font(.caption).foregroundStyle(.secondary)
              if case let .flag(reason) = line.kind {
                Text(reason.label).font(.caption2).foregroundStyle(.orange)
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.buttonStyle(.plain)
          Toggle("Accept \(line.field.label)", isOn: Binding(
            get: { enabled.contains(line.id) },
            set: { if $0 { enabled.insert(line.id) } else { enabled.remove(line.id) } }
          )).labelsHidden()
        }
      }
    }
    .padding(.vertical, 3)
  }

  private func initializeToggles() {
    guard !initialized else { return }
    enabled = Set(activeLines.filter(\.startsOn).map(\.id))
    initialized = true
  }

  private func accept() {
    Task {
      guard await model.accept(contract, enabled: enabled) else { return }
      if let fileURL, let snapshot = model.undoSnapshot {
        do { try RefreshReceiptFile.save(snapshot, at: fileURL) }
        catch { receiptError = error.localizedDescription; return }
        onClaim(fileURL)
      } else if let sourceText, let snapshot = model.undoSnapshot, let onSavePasteReceipt {
        do { try await onSavePasteReceipt(sourceText, snapshot) }
        catch { receiptError = error.localizedDescription; return }
      }
      dismiss()
    }
  }

  private func claimAndClose() {
    if let fileURL { onClaim(fileURL) }
    dismiss()
  }
}

private extension RefreshDiff.Field {
  var label: String {
    switch self {
    case .status: "Status"
    case .hours: "Hours"
    case .website: "Website"
    case .price: "Price"
    case .knownFor: "Known for"
    case .dishes: "Dishes"
    case let .rating(site): "\(site) rating"
    case .menu: "Menu"
    case .booking: "Booking"
    case .bookingURL: "Booking link"
    case .walkInOnly: "Booking"
    }
  }
}

private extension RefreshDiff.FlagReason {
  var label: String {
    switch self {
    case .closed: "Closed or temporarily closed"
    case .closesDay: "Closes a day we believe is open"
    case .handHours: "Replaces a hand edit"
    case .recentWebsiteHours: "Disagrees with a recent reading from their site"
    case .websiteHost: "Website host changed"
    case .ratingDrop: "Rating dropped by a fifth of its scale"
    case .bookingChange: "Changes a booking rule"
    case .thirdPartyBooking: "Booking rule comes from another source"
    }
  }
}
