import BrightLightsPlaces
import SwiftUI

struct RefreshReviewView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model = PlaceRefreshReviewModel()
  @State private var selectedLine: RefreshDiff.Line?
  @State private var showingDeclined = false
  let contract: BLRefreshContract
  let fileURL: URL?
  let onClaim: (URL) -> Void
  var sourceText: String? = nil
  var onAccepted: (() async -> Void)? = nil

  var body: some View {
    List {
      Section {
        Text("\(model.summary.places) places · \(model.summary.additions) new facts · \(model.summary.changes) changes · \(model.summary.flags) flags · \(model.summary.confirmed) confirmed · \(model.summary.nothingFound) nothing found")
          .font(.subheadline).foregroundStyle(.secondary)
      }
      if !model.diff.leftOut.isEmpty {
        Section("Left out") {
          ForEach(model.diff.leftOut) { place in
            VStack(alignment: .leading) {
              Text(place.name).font(.headline)
              Text(place.reason.label).font(.subheadline).foregroundStyle(.secondary)
            }
          }
        }
      }
      reviewSection(.flags)
      if !model.notes.isEmpty {
        Section("Notes") {
          ForEach(model.notes) { place in
            VStack(alignment: .leading) {
              Text(place.place.name).font(.headline)
              if let note = place.note { Text(note).font(.subheadline) }
            }
          }
        }
      }
      reviewSection(.changes)
      reviewSection(.additions)
      if !model.declinedPlaces.isEmpty {
        Section {
          DisclosureGroup("Declined before · \(model.declinedPlaces.count) places", isExpanded: $showingDeclined) {
            ForEach(model.declinedPlaces) { placeDiff in placeRow(placeDiff, showing: { $0.kind == .declinedBefore }) }
          }
        }
      }
      if !model.confirmedPlaces.isEmpty {
        Section {
          DisclosureGroup("\(model.confirmedPlaces.count) places confirmed, nothing new") {
            ForEach(model.confirmedPlaces) { Text($0.place.name).font(.subheadline) }
          }
        }
      }
      if !model.nothingFoundPlaces.isEmpty {
        Section {
          DisclosureGroup("\(model.nothingFoundPlaces.count) places, nothing found") {
            ForEach(model.nothingFoundPlaces) { Text($0.place.name).font(.subheadline) }
          }
        }
      }
    }
    .navigationTitle("Review refresh")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Dismiss", role: .cancel) { claimAndClose() } }
      ToolbarItem(placement: .primaryAction) {
        Button(model.actionTitle) { accept() }
          .disabled(model.isApplying || model.contract == nil || model.diff.places.isEmpty)
      }
    }
    .task { await model.prepare(contract, fileURL: fileURL, sourceText: sourceText) }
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
    .alert("Refresh", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.clearError() } })) {
      Button("OK", role: .cancel) { model.clearError() }
    } message: { Text(model.errorMessage ?? "") }
  }

  @ViewBuilder private func reviewSection(_ section: PlaceRefreshReviewModel.Section) -> some View {
    let rows = model.places(in: section)
    if !rows.isEmpty {
      Section(section.rawValue) { ForEach(rows) { placeRow($0, showing: { $0.kind != .declinedBefore }) } }
    }
  }

  private func placeRow(_ placeDiff: RefreshDiff.PlaceDiff, showing: @escaping (RefreshDiff.Line) -> Bool) -> some View {
    let lines = placeDiff.lines.filter(showing)
    return VStack(alignment: .leading, spacing: 7) {
      HStack {
        VStack(alignment: .leading) {
          Text(placeDiff.place.name).font(.headline)
          if let note = placeDiff.note { Text(note).font(.subheadline).foregroundStyle(.secondary) }
        }
        Spacer()
        Toggle("All lines for \(placeDiff.place.name)", isOn: Binding(
          get: { model.isEnabled(lines) }, set: { model.setEnabled($0, for: lines) }
        )).labelsHidden()
      }
      ForEach(lines) { line in
        HStack(alignment: .top, spacing: 8) {
          Button { selectedLine = line } label: {
            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 5) {
                if let oldValue = line.oldValue { Text(oldValue).strikethrough().foregroundStyle(.secondary) }
                Text("\(line.field.label): \(line.newValue)")
              }.font(.subheadline)
              Text(line.sourceHost).font(.caption).foregroundStyle(.secondary)
              if case let .flag(reason) = line.kind { Text(reason.label).font(.caption2).foregroundStyle(.orange) }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.buttonStyle(.plain)
          Toggle("Accept \(line.field.label)", isOn: Binding(
            get: { model.isEnabled(line) }, set: { model.setEnabled($0, for: line) }
          )).labelsHidden()
        }
      }
    }
    .padding(.vertical, 3)
  }

  private func accept() {
    Task {
      guard await model.accept(onClaim: onClaim) else { return }
      await onAccepted?()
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

private extension RefreshDiff.LeftOut.Reason {
  var label: String {
    switch self {
    case .gone: "No longer in Places"
    case .sharedRef: "Matches more than one place"
    case let .renamed(name): "Now called \(name)"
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
