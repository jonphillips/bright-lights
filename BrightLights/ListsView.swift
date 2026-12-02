import BrightLightsPlaces
import BrightLightsSchema
import Sharing
import SQLiteData
import SwiftUI

struct ListsView: View {
  @Environment(AppRouter.self) private var router
  @FetchAll(PlaceList.order(by: \.title)) private var lists: [PlaceList]
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @State private var model = ListsModel()
  @State private var renaming: PlaceList?
  @State private var renameTitle = ""
  @State private var renamePublisher = ""
  @State private var deleting: PlaceList?
  @State private var errorMessage: String?

  var body: some View {
    List {
      if lists.isEmpty {
        ContentUnavailableView("No lists yet", systemImage: "list.number",
          description: Text("Open a page in Capture and choose Import as list."))
      }
      ForEach(lists) { list in
        NavigationLink(destination: PlaceListDetailView(list: list)) {
          let rows = entries.filter { $0.listID == list.id }
          let projection = PlaceListProjection(entries: rows, places: places)
          HStack(spacing: 14) {
            ZStack {
              Circle().stroke(.quaternary, lineWidth: 5)
              Circle().trim(from: 0, to: projection.score.total == 0 ? 0 :
                min(1, Double(projection.score.been) / Double(projection.score.total)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
              Text("\(projection.score.been)").font(.caption.weight(.semibold))
            }.frame(width: 40, height: 40)
            VStack(alignment: .leading) {
              Text(list.title).font(.headline)
              Text("\(projection.score.been) of \(projection.score.total) · \(list.publisher ?? "")")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        .contextMenu {
          Button("Rename") {
            renaming = list; renameTitle = list.title; renamePublisher = list.publisher ?? ""
          }
          Button("Open page", systemImage: "safari") {
            if let url = URL(string: list.pageURL) { router.capture(url) }
          }
          Button("Delete list", systemImage: "trash", role: .destructive) { deleting = list }
        }
      }
    }
    .navigationTitle("Lists")
    .alert("Rename list", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
      TextField("Title", text: $renameTitle)
      TextField("Publisher", text: $renamePublisher)
      Button("Save") { saveRename() }
      Button("Cancel", role: .cancel) { renaming = nil }
    }
    .confirmationDialog("Delete this list? Its places will stay in Places.", isPresented: Binding(
      get: { deleting != nil }, set: { if !$0 { deleting = nil } }
    ), titleVisibility: .visible) {
      Button("Delete list", role: .destructive) { deleteList() }
      Button("Cancel", role: .cancel) { deleting = nil }
    }
    .alert("Couldn't update list", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private func saveRename() {
    guard let renaming else { return }
    let title = renameTitle
    let publisher = renamePublisher.isEmpty ? nil : renamePublisher
    Task {
      do {
        try await model.rename(listID: renaming.id, title: title, publisher: publisher)
      } catch { errorMessage = error.localizedDescription }
      self.renaming = nil
    }
  }

  private func deleteList() {
    guard let deleting else { return }
    Task {
      do { try await model.delete(listID: deleting.id) }
      catch { errorMessage = error.localizedDescription }
      self.deleting = nil
    }
  }
}

private struct PlaceListDetailView: View {
  @FetchAll private var allEntries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @State private var model = ListsModel()
  @Shared(.currentPersonID) private var currentPersonIDString
  @State private var showingBeen: Place?
  @State private var openPlace: Place?
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var errorMessage: String?
  let list: PlaceList

  private var projection: PlaceListProjection {
    PlaceListProjection(entries: allEntries.filter { $0.listID == list.id }, places: places)
  }
  private var visibleRows: [PlaceListProjection.Row] {
    selectedFilter == .all ? projection.rows : projection.notYetRows
  }

  var body: some View {
    List {
      Section {
        Text("\(projection.score.been) of \(projection.score.total) · \(projection.score.ourPlaces) our places · \(projection.score.notForUs) not for us")
          .font(.subheadline.weight(.medium))
        Picker("Show", selection: $selectedFilter) {
          ForEach(ListPlaceFilter.allCases) { filter in Text(filter.title).tag(filter) }
        }.pickerStyle(.segmented)
      }
      Section {
        ForEach(visibleRows) { row in
          PlaceListRow(row: row, onBeen: { showingBeen = row.place })
            .contentShape(Rectangle())
            .contextMenu {
              Button("Open place") { openPlace = row.place }
              if case .toTry = row.place.standing { Button("Log visit") { showingBeen = row.place } }
            }
            .swipeActions(edge: .trailing) {
              if case .toTry = row.place.standing {
                Button("Been", systemImage: "checkmark") { markBeen(row.place, verdict: nil) }.tint(.green)
              }
            }
        }
      }
      if !projection.formerRows.isEmpty {
        Section("Formerly on the list") {
          ForEach(projection.formerRows) { entry in
            VStack(alignment: .leading) {
              Text("\(entry.rank.map { "\($0). " } ?? "")\(entry.nameAsListed)")
              Text("Left \((entry.leftOn ?? .now).formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
    }
    .navigationTitle(list.title)
    .sheet(item: $openPlace) { place in NavigationStack { PlaceDetailView(place: place) } }
    .sheet(item: $showingBeen) { place in
      BeenSheet(place: place) { verdict, day, meal in markBeen(place, verdict: verdict, visitDay: day, meal: meal) }
    }
    .alert("Couldn't update place", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private func markBeen(_ place: Place, verdict: Verdict?, visitDay: Date? = nil, meal: Meal? = nil) {
    let authorID = UUID(uuidString: currentPersonIDString)
    Task {
      do {
        try await model.markBeen(placeID: place.id, verdict: verdict, visitDay: visitDay, meal: meal, authorID: authorID)
      } catch { errorMessage = error.localizedDescription }
      showingBeen = nil
    }
  }
}

private struct PlaceListRow: View {
  let row: PlaceListProjection.Row
  let onBeen: () -> Void
  var body: some View {
    HStack(spacing: 10) {
      NavigationLink(destination: PlaceDetailView(place: row.place)) {
        HStack(spacing: 10) {
          Text(row.entry.rank.map(String.init) ?? "—").font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
          VStack(alignment: .leading, spacing: 3) {
            Text(row.entry.nameAsListed).font(.headline)
            if let details = row.entry.detailsAsListed { Text(details).font(.caption).foregroundStyle(.secondary) }
            if let verdict = verdictText(row.place.standing) { Text(verdict).font(.caption).foregroundStyle(.secondary) }
          }
        }
      }
      Spacer()
      switch row.place.standing {
      case .tried: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      case .notForUs: Text("Not for us").font(.caption).foregroundStyle(.secondary)
      case .toTry: Button(action: onBeen) { Image(systemName: "circle").font(.title3) }.buttonStyle(.plain).accessibilityLabel("Been")
      }
    }
  }

  private func verdictText(_ standing: PlaceStanding) -> String? {
    if case let .tried(verdict?) = standing {
      switch verdict { case .ourPlace: "Our place"; case .wouldReturn: "Would return"; case .onceWasEnough: "Once was enough" }
    } else { nil }
  }
}

private struct BeenSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var verdict: Verdict?
  @State private var logsVisit = false
  @State private var visitDay = Date.now
  @State private var meal: Meal?
  let place: Place
  let save: (Verdict?, Date?, Meal?) -> Void
  var body: some View {
    NavigationStack {
      Form {
        Section("Been") {
          Text(place.name)
          Picker("Verdict", selection: $verdict) {
            Text("Decide later").tag(Verdict?.none)
            ForEach(Verdict.allCases, id: \.self) { value in Text(verdictTitle(value)).tag(Verdict?.some(value)) }
          }
          Toggle("Log a visit", isOn: $logsVisit)
          if logsVisit {
            DatePicker("Day", selection: $visitDay, displayedComponents: .date)
            Picker("Meal", selection: $meal) {
              Text("Any time").tag(Meal?.none)
              ForEach(Meal.allCases, id: \.self) { value in Text(value.title).tag(Meal?.some(value)) }
            }
          }
        }
      }
      .navigationTitle("Been")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Later") { save(nil, nil, nil) } }
        ToolbarItem(placement: .confirmationAction) { Button("Save") { save(verdict, logsVisit ? visitDay : nil, logsVisit ? meal : nil) } }
      }
    }
  }
  private func verdictTitle(_ value: Verdict) -> String {
    switch value { case .ourPlace: "Our place"; case .wouldReturn: "Would return"; case .onceWasEnough: "Once was enough" }
  }
}

private enum ListPlaceFilter: String, CaseIterable, Identifiable {
  case all
  case notYet
  var id: Self { self }
  var title: String { self == .all ? "All" : "Not yet" }
}
