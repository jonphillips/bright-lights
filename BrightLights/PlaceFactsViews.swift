import BrightLightsPlaces
import BrightLightsSchema
import BookingWindowKit
import CoreLocation
import Dependencies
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
    guard !searchText.isEmpty else { return places }
    return places.filter { $0.name.localizedStandardContains(searchText) }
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

  var body: some View {
    let facts = place.facts
    if hasAbout(facts) {
      Section("About") {
        if let price = facts.priceLevel, let source = facts.dossier.sources.priceLevel {
          PlaceFactRow(value: "Price: \(String(repeating: "$", count: price))", source: source,
            websiteURL: place.websiteURL) { removeFact(.priceLevel) }
        }
        if let knownFor = facts.dossier.knownFor {
          PlaceFactRow(value: "Known for: \(knownFor.value)", source: knownFor.source,
            websiteURL: place.websiteURL) { removeFact(.knownFor) }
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
    facts.priceLevel != nil || facts.dossier.knownFor != nil || !facts.dossier.dishes.isEmpty
      || !facts.dossier.ratings.isEmpty || facts.dossier.menuURL != nil
  }

}

private enum BookingRuleKind: String, CaseIterable, Identifiable {
  case daysAhead
  case sameDayMonthsAhead
  case monthly
  case fixedDate
  case anyTime
  case walkInOnly

  var id: Self { self }
  var title: String {
    switch self {
    case .daysAhead: "Days ahead"
    case .sameDayMonthsAhead: "Same day N months before"
    case .monthly: "On a day each month"
    case .fixedDate: "A fixed date"
    case .anyTime: "Any time"
    case .walkInOnly: "Walk-in only"
    }
  }
}

struct BookingRuleEditor: View {
  @Environment(\.dismiss) private var dismiss
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  let place: Place
  @State private var kind: BookingRuleKind = .daysAhead
  @State private var daysAhead = 30
  @State private var monthsAhead = 1
  @State private var dayOfMonth = 1
  @State private var opensOn = Date.now
  @State private var opensAt = Date.now
  @State private var hasOpeningTime = true
  @State private var bookingURL = ""
  @State private var didLoad = false
  @State private var isSaving = false
  @State private var errorMessage: String?

  var body: some View {
    Form {
      Section("Booking rule") {
        StackedFormField(title: "Kind") {
          Picker("Kind", selection: $kind) {
            ForEach(BookingRuleKind.allCases) { Text($0.title).tag($0) }
          }
          .labelsHidden()
        }
        switch kind {
        case .daysAhead:
          integerField("Days ahead", value: $daysAhead)
          openingTimeField
        case .sameDayMonthsAhead:
          integerField("Months before", value: $monthsAhead)
          openingTimeField
        case .monthly:
          integerField("Day of month", value: $dayOfMonth)
          integerField("Months before", value: $monthsAhead)
          openingTimeField
        case .fixedDate:
          StackedFormField(title: "Opens on") { DatePicker("Opens on", selection: $opensOn, displayedComponents: .date).labelsHidden() }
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
      ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(isSaving || !isValid) }
    }
    .task { loadIfNeeded() }
    .alert("Couldn't save booking rule", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) { Button("OK", role: .cancel) { errorMessage = nil } } message: { Text(errorMessage ?? "") }
  }

  @ViewBuilder
  private var openingTimeField: some View {
    Toggle("Opening time stated", isOn: $hasOpeningTime)
    if hasOpeningTime {
      StackedFormField(title: "Opens at") { DatePicker("Opens at", selection: $opensAt, displayedComponents: .hourAndMinute).labelsHidden() }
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
    TextField("URL", text: $bookingURL).keyboardType(.URL).textInputAutocapitalization(.never)
    #else
    TextField("URL", text: $bookingURL)
    #endif
  }

  private var isValid: Bool {
    switch kind {
    case .daysAhead: daysAhead >= 0
    case .sameDayMonthsAhead: monthsAhead >= 0
    case .monthly: (1...31).contains(dayOfMonth) && monthsAhead >= 0
    case .fixedDate, .anyTime, .walkInOnly: true
    }
  }

  private func loadIfNeeded() {
    guard !didLoad else { return }
    didLoad = true
    bookingURL = place.facts.bookingURL ?? ""
    guard let window = place.facts.bookingWindow else {
      if place.facts.dossier.walkInOnly { kind = .walkInOnly }
      return
    }
    switch window.rule {
    case let .daysAhead(days, time): kind = .daysAhead; daysAhead = days; setTime(time)
    case let .sameDayMonthsAhead(months, time): kind = .sameDayMonthsAhead; monthsAhead = months; setTime(time)
    case let .monthly(day, months, time): kind = .monthly; dayOfMonth = day; monthsAhead = months; setTime(time)
    case let .fixedDate(value):
      kind = .fixedDate
      opensOn = value.date.date(in: TimeZone(identifier: window.timeZoneID) ?? .current) ?? dateNow
      opensAt = date(for: value.time)
    case .anyTime: kind = .anyTime
    }
  }

  private func setTime(_ time: LocalTime?) {
    hasOpeningTime = time != nil
    if let time { opensAt = date(for: time) }
  }

  private func date(for time: LocalTime) -> Date {
    let calendar = Calendar.current
    var components = calendar.dateComponents([.year, .month, .day], from: dateNow)
    components.hour = time.hour
    components.minute = time.minute
    return calendar.date(from: components) ?? dateNow
  }

  private func localTime() -> LocalTime? {
    guard hasOpeningTime else { return nil }
    let components = Calendar.current.dateComponents([.hour, .minute], from: opensAt)
    return LocalTime(hour: components.hour ?? 0, minute: components.minute ?? 0)
  }

  private func makeRule(in timeZone: TimeZone) -> BookingWindowRule {
    switch kind {
    case .daysAhead: .daysAhead(daysAhead, releaseTime: localTime())
    case .sameDayMonthsAhead: .sameDayMonthsAhead(monthsAhead, releaseTime: localTime())
    case .monthly: .monthly(dayOfMonth: dayOfMonth, monthsAhead: monthsAhead, releaseTime: localTime())
    case .fixedDate:
      .fixedDate(LocalDateTime(
        date: LocalDate(date: opensOn, in: timeZone), time: localTime() ?? LocalTime(hour: 0, minute: 0)!
      ))
    case .anyTime, .walkInOnly: .anyTime
    }
  }

  private func save() {
    isSaving = true
    Task {
      do {
        let now = dateNow
        var facts = place.facts
        facts.bookingURL = bookingURL.isEmpty ? nil : bookingURL
        facts.dossier.sources.bookingURL = bookingURL.isEmpty ? nil : PlaceSource(url: bookingURL, at: now)
        facts.dossier.walkInOnly = kind == .walkInOnly
        if kind == .walkInOnly {
          facts.bookingWindow = nil
        } else {
          let previousWindow = place.facts.bookingWindow
          let previousZoneID = previousWindow?.timeZoneID ?? "America/New_York"
          var zoneID = previousZoneID
          var rule = makeRule(in: TimeZone(identifier: previousZoneID) ?? .current)
          if previousWindow?.rule != rule {
            zoneID = await resolvedTimeZoneID()
            rule = makeRule(in: TimeZone(identifier: zoneID) ?? .current)
          }
          facts.bookingWindow = PlaceBookingWindow(rule: rule, timeZoneID: zoneID, source: .hand, foundAt: now)
        }
        let updatedFacts = facts
        try await database.write { db in try PlaceOperations.setFacts(updatedFacts, for: place.id, now: now, in: db) }
        dismiss()
      } catch { errorMessage = error.localizedDescription }
      isSaving = false
    }
  }

  private func resolvedTimeZoneID() async -> String {
    let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
    if let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first,
      let timeZone = placemark.timeZone { return timeZone.identifier }
    return "America/New_York"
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

private struct PlaceFactRow: View {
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
