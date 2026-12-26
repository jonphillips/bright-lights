import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import SQLiteData
import SwiftUI

struct PlaceBusinessStatusBanner: View {
  let place: Place
  let removeFact: (PlaceFact) -> Void

  var body: some View {
    if let status = place.facts.businessStatus, status != .open,
      let source = place.facts.dossier.sources.businessStatus {
      VStack(alignment: .leading, spacing: 4) {
        Text(status == .closed ? "Closed for good" : "Temporarily closed")
          .font(.headline)
        PlaceSourceLine(source: source, websiteURL: place.websiteURL)
      }
      .contextMenu {
        Button("Remove", systemImage: "trash", role: .destructive) { removeFact(.businessStatus) }
      }
    }
  }
}

struct PlaceFactsDebugView: View {
  @Environment(\.dismiss) private var dismiss
  @FetchAll(Place.order(by: \.name)) private var places: [Place]
  @State private var model = PlaceFactsModel()
  @State private var searchText = ""
  @State private var errorMessage: String?

  private var filteredPlaces: [Place] {
    places.filter { searchText.isEmpty || $0.name.localizedStandardContains(searchText) }
      .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
  }

  var body: some View {
    List {
      Section {
        Text("Seeded facts are invented and sync to the shared household. Clear them after the device pass.")
          .font(.footnote).foregroundStyle(.secondary)
      }
      Section("Choose a place") {
        ForEach(filteredPlaces) { place in
          Text(place.name)
            .contextMenu {
              Button("Seed sample dossier", systemImage: "sparkles") { seed(place) }
              Button("Clear place facts", systemImage: "trash", role: .destructive) { clear(place) }
            }
        }
      }
    }
    .searchable(text: $searchText, prompt: "Find a place")
    .navigationTitle("Place facts debug")
    .alert("Couldn't update place facts", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private func seed(_ place: Place) {
    Task {
      do {
        try await model.seedSampleFacts(for: place.id)
        dismiss()
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private func clear(_ place: Place) {
    Task {
      do {
        try await model.clearFacts(for: place.id)
        dismiss()
      } catch { errorMessage = error.localizedDescription }
    }
  }
}

struct PlaceFactsDetailSections: View {
  let place: Place
  let removeFact: (PlaceFact) -> Void
  let editBooking: () -> Void
  let setTrying: (Bool) -> Void

  var body: some View {
    let facts = place.facts
    if hasAbout(facts) {
      Section("About") {
        if let price = facts.priceLevel, let source = facts.dossier.sources.priceLevel {
          PlaceFactRow(value: "Price: \(String(repeating: "$", count: price))", source: source,
            websiteURL: place.websiteURL) { removeFact(.priceLevel) }
        }
        if let firstDish = facts.dossier.dishes.first {
          PlaceFactRow(value: "Dishes: \(facts.dossier.dishes.map(\.value).formatted(.list(type: .and)))",
            source: firstDish.source, websiteURL: place.websiteURL) { removeFact(.dishes) }
        }
        ForEach(facts.dossier.ratings) { rating in
          PlaceFactRow(value: "\(rating.site) \(rating.value.formatted(.number.precision(.fractionLength(0...1)))) of \(rating.scale.formatted(.number.precision(.fractionLength(0...1)))) · \(rating.count.formatted()) reviews",
            source: PlaceSource(url: rating.url, at: rating.seenAt), websiteURL: place.websiteURL) {
            removeFact(.rating(site: rating.site))
          }
        }
        if let menu = facts.dossier.menuURL, let url = URL(string: menu.value) {
          VStack(alignment: .leading, spacing: 4) {
            Link("Menu", destination: url)
            PlaceSourceLine(source: menu.source, websiteURL: place.websiteURL)
          }
          .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { removeFact(.menuURL) }
          }
        }
      }
    }
    Section("Booking") {
      if place.canTryForTable {
        Toggle("Try for a table", isOn: Binding(get: { place.triesForTableSince != nil }, set: { setTrying($0) }))
          .accessibilityIdentifier("place-try-for-table")
        if place.triesForTableSince != nil && facts.bookingWindow == nil {
          Text("No booking rule yet. The next refresh looks for one.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      Button("Edit", systemImage: "pencil", action: editBooking)
        if let window = facts.bookingWindow {
          VStack(alignment: .leading, spacing: 4) {
            Text(window.rule.summary)
            if window.source == .hand {
              Text(PlaceSourceCaption.makeHand(at: window.foundAt)).font(.caption).foregroundStyle(.secondary)
            } else if let sourceURL = window.sourceURL {
              PlaceSourceLine(source: PlaceSource(url: sourceURL, quote: window.quote, at: window.foundAt),
                websiteURL: place.websiteURL)
            }
          }
          .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { removeFact(.bookingWindow) }
          }
        } else if facts.dossier.walkInOnly {
          PlaceFactRow(value: "Walk-in only", source: facts.dossier.sources.bookingURL,
            websiteURL: place.websiteURL) { removeFact(.walkInOnly) }
        }
        if let bookingURL = facts.bookingURL, let url = URL(string: bookingURL) {
          VStack(alignment: .leading, spacing: 4) {
            Link("Book", destination: url)
            if let source = facts.dossier.sources.bookingURL {
              PlaceSourceLine(source: source, websiteURL: place.websiteURL)
            }
          }
          .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { removeFact(.bookingURL) }
          }
        }
    }
  }

  private func hasAbout(_ facts: PlaceFacts) -> Bool {
    facts.priceLevel != nil || !facts.dossier.dishes.isEmpty
      || !facts.dossier.ratings.isEmpty || facts.dossier.menuURL != nil
  }

}

struct BookingRuleEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model: BookingRuleEditorModel

  init(place: Place) {
    _model = State(initialValue: BookingRuleEditorModel(place: place))
  }

  var body: some View {
    Form {
      Section("Booking rule") {
        StackedFormField(title: "Kind") {
          Picker("Kind", selection: $model.kind) {
            ForEach(BookingRuleKind.allCases) { Text($0.title).tag($0) }
          }
          .labelsHidden()
        }
        switch model.kind {
        case .daysAhead:
          integerField("Days ahead", value: $model.daysAhead)
          openingTimeField
        case .sameDayMonthsAhead:
          integerField("Months before", value: $model.monthsAhead)
          openingTimeField
        case .monthly:
          integerField("Day of month", value: $model.dayOfMonth)
          integerField("Months before", value: $model.monthsAhead)
          openingTimeField
        case .fixedDate:
          StackedFormField(title: "Opens on") { DatePicker("Opens on", selection: $model.opensOn, displayedComponents: .date).labelsHidden() }
          openingTimeField
        case .anyTime, .walkInOnly: EmptyView()
        }
      }
      Section("Booking link") {
        StackedFormField(title: "URL") { urlField }
      }
    }
    .navigationTitle("Booking rule")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(model.isSaving || !model.isValid) }
    }
    .alert("Couldn't save booking rule", isPresented: Binding(
      get: { model.errorMessage != nil }, set: { if !$0 { model.clearError() } }
    )) { Button("OK", role: .cancel) { model.clearError() } } message: { Text(model.errorMessage ?? "") }
  }

  @ViewBuilder
  private var openingTimeField: some View {
    Toggle("Opening time stated", isOn: $model.hasOpeningTime)
    if model.hasOpeningTime {
      StackedFormField(title: "Opens at") { DatePicker("Opens at", selection: $model.opensAt, displayedComponents: .hourAndMinute).labelsHidden() }
    }
  }

  private func integerField(_ title: String, value: Binding<Int>) -> some View {
    StackedFormField(title: title) {
      #if os(iOS)
      TextField(title, value: value, format: .number).keyboardType(.numberPad)
      #else
      TextField(title, value: value, format: .number)
      #endif
    }
  }

  @ViewBuilder
  private var urlField: some View {
    #if os(iOS)
    TextField("URL", text: $model.bookingURL).keyboardType(.URL).textInputAutocapitalization(.never)
    #else
    TextField("URL", text: $model.bookingURL)
    #endif
  }

  private func save() {
    Task {
      if await model.save() { dismiss() }
    }
  }
}

private struct StackedFormField<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.subheadline).foregroundStyle(.secondary)
      content.frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 4)
  }
}

struct PlaceFactRow: View {
  let value: String
  let source: PlaceSource?
  let websiteURL: String?
  let remove: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(value)
      if let source { PlaceSourceLine(source: source, websiteURL: websiteURL) }
    }
    .contextMenu {
      Button("Remove", systemImage: "trash", role: .destructive, action: remove)
    }
  }
}

private struct PlaceSourceLine: View {
  @State private var isShowingSource = false
  let source: PlaceSource
  let websiteURL: String?

  var body: some View {
    if let url = URL(string: source.url) {
      Button(PlaceSourceCaption.make(sourceURL: source.url, at: source.at, websiteURL: websiteURL)) {
        isShowingSource = true
      }
        .font(.caption)
        .sheet(isPresented: $isShowingSource) {
          NavigationStack {
            Form {
              if let quote = source.quote, !quote.isEmpty {
                Section("From the page") { Text(quote) }
              }
              Section { Link("Open source page", destination: url) }
            }
            .navigationTitle("Source")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isShowingSource = false } } }
          }
          .presentationDetents([.medium])
        }
    } else {
      Text(PlaceSourceCaption.make(sourceURL: source.url, at: source.at, websiteURL: websiteURL))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}

struct PlaceKindRepairView: View {
  @State private var model = PlaceKindRepairModel()
  @State private var retryCount = 0

  var body: some View {
    List {
      if model.isLookingUp {
        Text("Looking up \(model.completed) of \(model.total)")
      }
      if model.otherCount > 0 {
        Text(model.otherCount == 1 ? "1 place is also Other in Apple Maps." : "\(model.otherCount) places are also Other in Apple Maps.")
      }
      if !model.failures.isEmpty {
        Text(model.failures.count == 1 ? "1 lookup failed." : "\(model.failures.count) lookups failed.")
        if model.changedCount == nil {
          Button("Try again") { retryCount += 1 }
            .disabled(model.isLookingUp)
        }
      }
      ForEach(PlaceKind.allCases.filter { kind in model.rows.contains { $0.kind == kind } }, id: \.self) { kind in
        Section(kind.rawValue.capitalized) {
          ForEach(model.rows.filter { $0.kind == kind }) { row in
            Toggle(isOn: Binding(get: {
              model.rows.first { $0.id == row.id }?.selected ?? false
            }, set: { model.select($0, id: row.id) })) {
              VStack(alignment: .leading) {
                Text(row.place.name)
                if let address = row.place.address { Text(address).font(.caption).foregroundStyle(.secondary) }
                if row.wasEdited { Text("Edited since it was added").font(.caption).foregroundStyle(.secondary) }
              }
            }
          }
        }
      }
      if let count = model.changedCount {
        Text(count == 1 ? "1 place changed." : "\(count) places changed.")
      } else {
        Button(model.selectedCount == 1 ? "Change 1 place" : "Change \(model.selectedCount) places") { Task { await model.apply() } }
          .disabled(model.isLookingUp || model.isApplying || model.selectedCount == 0)
      }
    }
    .navigationTitle("Places saved as Other")
    .task(id: retryCount) { await model.load() }
    .alert("Couldn't update places", isPresented: Binding(
      get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { model.errorMessage = nil }
    } message: { Text(model.errorMessage ?? "") }
  }
}
