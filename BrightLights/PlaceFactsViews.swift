import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import SQLiteData
import SwiftUI

struct PlaceBusinessStatusBanner: View {
  let place: Place
  let removeFact: (PlaceFact) -> Void

  var body: some View {
    if let facts = place.facts, let status = facts.businessStatus, status != .open,
      let source = facts.dossier.sources.businessStatus {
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

  var body: some View {
    if let facts = place.facts {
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
          ForEach(facts.dossier.dishes) { dish in
            PlaceFactRow(value: "\(dish.value)", source: dish.source, websiteURL: place.websiteURL) {
              removeFact(.dishes)
            }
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
      if hasBooking(facts) {
        Section("Booking") {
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
    }
  }

  private func hasAbout(_ facts: PlaceFacts) -> Bool {
    facts.priceLevel != nil || facts.dossier.knownFor != nil || !facts.dossier.dishes.isEmpty
      || !facts.dossier.ratings.isEmpty || facts.dossier.menuURL != nil
  }

  private func hasBooking(_ facts: PlaceFacts) -> Bool {
    facts.bookingWindow != nil || facts.dossier.walkInOnly || facts.bookingURL != nil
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
