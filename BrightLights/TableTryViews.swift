import BrightLightsPlaces
import BrightLightsSchema
import Sharing
import SwiftUI

/// A try in Coming up: the next night to open, and what's already open. Tapping books, else shows the place.
struct TableTryRow: View {
  let tableTry: TableTry
  let now: Date
  var showOnlyOpenDays = false

  var body: some View {
    if let url = tableTry.place.facts.bookingURL.flatMap(URL.init(string:)) {
      Link(destination: url) { label.frame(maxWidth: .infinity, alignment: .leading) }
    } else {
      NavigationLink { PlaceDetailView(place: tableTry.place) } label: { label }
    }
  }

  private var label: some View {
    VStack(alignment: .leading, spacing: 3) {
      if showOnlyOpenDays {
        Text("\(tableTry.place.name) · \(TableTry.dayRanges(tableTry.openDays(now: now)))")
        Text("Open now").font(.caption).foregroundStyle(.secondary)
      } else {
        Text(tableTry.comingUpLabel(now: now))
      }
      if !showOnlyOpenDays, let detail = tableTry.comingUpDetail(now: now) {
        Text(detail).font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

/// A stay's restaurants being tried for and not yet booked, and the ones skipped this time.
struct StayTableSection: View {
  let stay: Stay
  let places: [Place]
  let planItems: [StayPlanItem]
  let outcomes: [TableOutcome]
  let now: Date
  let model: TableActionsModel

  private struct Unsettled: Identifiable {
    let place: Place
    let lines: [String]
    var id: Place.ID { place.id }
  }

  private var unsettled: [Unsettled] {
    let openings = StayOpenings(places: places, stays: [stay], planItems: planItems, outcomes: outcomes, now: now)
    let tries = openings.tries.map { tableTry in
      let summary = tableTry.openingSummary(now: now)
      let open = tableTry.nextOpening(now: now) == nil ? nil : tableTry.comingUpDetail(now: now)
      return Unsettled(place: tableTry.place, lines: [summary, open].compactMap { $0 })
    }
    // A pin with a day narrows the try to that day.
    let narrowed = openings.triedPins(now: now).map { opening in
      let moment = opening.hasPassed ? "Open now" : "Opens \(opening.openingDescription())"
      return Unsettled(place: opening.place, lines: ["\(moment) \(opening.targetDescription)"])
    }
    return (tries + narrowed).sorted { NameOrder.areInIncreasingOrder($0.place.name, $1.place.name) }
  }

  private var skipped: [Place] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    guard stay.dayRange(calendar: calendar).upperBound >= calendar.startOfDay(for: now) else { return [] }
    let ids = Set(outcomes.filter { $0.stayID == stay.id && $0.outcome == .skipped }.map(\.placeID))
    return places.filter { ids.contains($0.id) }
      .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
  }

  var body: some View {
    let unsettled = unsettled
    let skipped = skipped
    if !unsettled.isEmpty || !skipped.isEmpty {
      Section("Trying for a table") {
        ForEach(unsettled) { row in
          NavigationLink { PlaceDetailView(place: row.place) } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(row.place.name)
              ForEach(row.lines, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            }
          }
          .accessibilityIdentifier("stay-table-try-\(row.place.id.uuidString)")
          .tableActions(place: row.place, stay: stay, pin: planItems.first {
            $0.stayID == stay.id && $0.placeID == row.place.id
          }, model: model)
        }
        ForEach(skipped) { place in
          HStack(spacing: 12) {
            NavigationLink { PlaceDetailView(place: place) } label: {
              VStack(alignment: .leading, spacing: 3) {
                Text(place.name)
                Text("Not this time").font(.caption)
              }
              .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Try after all") {
              Task { await model.clearOutcomeButtonTapped(placeID: place.id, stayID: stay.id) }
            }
            .buttonStyle(.bordered)
          }
        }
      }
    }
  }
}

/// The system editor creates an event in the calendar the user chooses.
#if os(iOS)
import EventKit
import EventKitUI
import CalendarKit

struct BookingEventEditor: UIViewControllerRepresentable {
  let event: AppEvent

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeUIViewController(context: Context) -> EKEventEditViewController {
    let controller = EKEventEditViewController()
    let native = EKEvent(eventStore: context.coordinator.store)
    native.title = event.title
    native.startDate = event.start
    native.endDate = event.end
    native.url = event.url
    native.notes = event.notes
    native.alarms = event.alarmOffsets.map { EKAlarm(relativeOffset: $0) }
    controller.eventStore = context.coordinator.store
    controller.event = native
    controller.editViewDelegate = context.coordinator
    return controller
  }

  func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

  final class Coordinator: NSObject, EKEventEditViewDelegate {
    let store = EKEventStore()

    func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
      MainActor.assumeIsolated { controller.dismiss(animated: true) }
    }
  }
}
#endif

struct ComingUpTableActions: View {
  let table: TableTry
  let pin: StayPlanItem?
  let model: TableActionsModel
  @Shared(.currentPersonID) private var currentPersonIDString

  var body: some View {
    HStack {
      Button("Got it") { model.gotItButtonTapped(place: table.place, stay: table.stay, pin: pin) }
      Button("Not this time") {
        let authorID = UUID(uuidString: currentPersonIDString)
        Task { await model.notThisTimeButtonTapped(placeID: table.place.id, stayID: table.stay.id, authorID: authorID) }
      }
    }
    .buttonStyle(.bordered)
    .font(.caption)
  }
}

extension View {
  /// Got it and Not this time, in a row's context menu and its trailing swipe.
  func tableActions(place: Place, stay: Stay, pin: StayPlanItem?, model: TableActionsModel) -> some View {
    modifier(TableActions(place: place, stay: stay, pin: pin, model: model))
  }

  /// The Got it sheet and any failed write, once for a screen.
  func tableActionsPresentation(_ model: TableActionsModel) -> some View {
    modifier(TableActionsPresentation(model: model))
  }
}

private struct TableActions: ViewModifier {
  let place: Place
  let stay: Stay
  let pin: StayPlanItem?
  let model: TableActionsModel
  @Shared(.currentPersonID) private var currentPersonIDString

  func body(content: Content) -> some View {
    content
      .contextMenu { buttons }
      .swipeActions(edge: .trailing, allowsFullSwipe: false) { buttons }
  }

  @ViewBuilder private var buttons: some View {
    Button("Got it", systemImage: "checkmark.circle") {
      model.gotItButtonTapped(place: place, stay: stay, pin: pin)
    }
    .tint(.green)
    Button("Not this time", systemImage: "xmark.circle") {
      let authorID = UUID(uuidString: currentPersonIDString)
      Task { await model.notThisTimeButtonTapped(placeID: place.id, stayID: stay.id, authorID: authorID) }
    }
    .tint(.orange)
  }
}

private struct TableActionsPresentation: ViewModifier {
  @Bindable var model: TableActionsModel
  @Shared(.currentPersonID) private var currentPersonIDString

  func body(content: Content) -> some View {
    content
      .sheet(item: $model.draft) { draft in
        NavigationStack {
          GotItSheet(draft: draft) { draft in
            let authorID = UUID(uuidString: currentPersonIDString)
            Task { await model.saveButtonTapped(draft, authorID: authorID) }
          }
        }
      }
      .alert("Couldn't save the table", isPresented: Binding(
        get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
      )) {
        Button("OK", role: .cancel) {}
      } message: { Text(model.errorMessage ?? "") }
  }
}

private struct GotItSheet: View {
  @State var draft: GotItDraft
  let save: (GotItDraft) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Form {
      Section(draft.placeName) {
        Picker("Night", selection: $draft.night) {
          ForEach(draft.nights, id: \.self) { night in Text(title(night)).tag(night) }
        }
        if !draft.meals.isEmpty {
          Picker("Meal", selection: $draft.meal) {
            ForEach(draft.meals, id: \.self) { Text($0.title).tag(Optional($0)) }
          }
        }
      }
    }
    .navigationTitle("Got it")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {
          save(draft)
          dismiss()
        }
      }
    }
  }

  private func title(_ night: Date) -> String {
    night.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "America/New_York")!)
      .weekday(.abbreviated).month(.abbreviated).day())
  }
}
