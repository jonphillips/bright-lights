import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import SQLiteData

/// What the Got it sheet asks: which night, and which meal when the place serves more than one.
public struct GotItDraft: Identifiable, Equatable, Sendable {
  public let placeID: Place.ID
  public let placeName: String
  public let stayID: Stay.ID
  public let nights: [Date]
  public let meals: [BrightLightsSchema.Meal]
  public var night: Date
  public var meal: BrightLightsSchema.Meal?

  public var id: String { "\(placeID.uuidString):\(stayID.uuidString)" }

  /// A pin's day and meal come first. Without a day, the sheet starts on the first night that can be booked,
  /// else the first night the place is open.
  public init(place: Place, stay: Stay, pin: StayPlanItem?, now: Date) {
    let calendar = BookingOpening.newYorkCalendar
    let pinnedDay = stay.pinDay(pin?.day, calendar: calendar)
    var nights = TableTry.stayNights(stay)
    if let pinnedDay, !nights.contains(pinnedDay) { nights = (nights + [pinnedDay]).sorted() }
    let today = calendar.startOfDay(for: now)
    let possible = nights.filter { $0 >= today && TableTry.isPossible(place, on: $0) }
    let bookable = possible.first { day in
      guard let window = place.facts.bookingWindow else { return false }
      return BookingOpening.moment(window: window, day: day, meal: place.tableMeal, now: now).map { $0 <= now } == true
    }
    let served = BrightLightsSchema.Meal.allCases.filter(place.meals.values.contains)

    placeID = place.id
    placeName = place.name
    stayID = stay.id
    self.nights = nights
    night = pinnedDay ?? bookable ?? possible.first ?? nights[0]
    // A pin can name a meal the place doesn't list: the sheet offers it too.
    let offered = BrightLightsSchema.Meal.allCases.filter { served.contains($0) || $0 == pin?.meal }
    meals = offered.count > 1 ? offered : []
    meal = pin?.meal ?? (served.isEmpty ? nil : place.tableMeal)
  }
}

/// Got it, Not this time and taking either back, from Possible Bookings and a stay's plan.
@MainActor
@Observable
public final class TableActionsModel {
  public var draft: GotItDraft?
  public var errorMessage: String?

  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var now

  public init() {}

  public func gotItButtonTapped(place: Place, stay: Stay, pin: StayPlanItem?) {
    draft = GotItDraft(place: place, stay: stay, pin: pin, now: now)
  }

  public func saveButtonTapped(_ draft: GotItDraft, authorID: UUID?) async {
    let now = now
    await write { db in
      try TableOperations.gotIt(placeID: draft.placeID, stayID: draft.stayID, day: draft.night,
        meal: draft.meal, authorID: authorID, now: now, in: db)
    }
  }

  public func notThisTimeButtonTapped(placeID: Place.ID, stayID: Stay.ID, authorID: UUID?) async {
    let now = now
    await write { db in
      try TableOperations.skip(placeID: placeID, stayID: stayID, authorID: authorID, now: now, in: db)
    }
  }

  /// Both Try after all and Not booked.
  public func clearOutcomeButtonTapped(placeID: Place.ID, stayID: Stay.ID) async {
    await write { db in try TableOperations.clearOutcome(placeID: placeID, stayID: stayID, in: db) }
  }

  private func write(_ operation: @escaping @Sendable (Database) throws -> Void) async {
    do { try await database.write { db in try operation(db) } }
    catch { errorMessage = error.localizedDescription }
  }
}
