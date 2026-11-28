import BrightLightsSchema
import Dependencies
import Observation
import Sharing
import SwiftUI

@MainActor
@Observable
final class StayErrandsModel {
  @ObservationIgnored @Dependency(\.remindersClient) private var remindersClient
  @ObservationIgnored @Shared(.remindersListID) private var remindersListID

  var lists: [RemindersList] = []
  var errands: [StayErrand] = []
  var access: RemindersAccess = .notDetermined
  var destination: Destination?
  var errorMessage: String?

  var selectedListID: String { remindersListID }
  var shouldOfferSetup: Bool { selectedListID.isEmpty || access != .authorized }

  func task() async {
    access = remindersClient.access()
    guard access == .authorized, !selectedListID.isEmpty else {
      errands = []
      return
    }
    do { errands = try await remindersClient.fetch(selectedListID) }
    catch { errorMessage = error.localizedDescription }
  }

  func setupButtonTapped() async {
    do {
      access = remindersClient.access()
      if access == .notDetermined {
        access = try await remindersClient.requestAccess() ? .authorized : .denied
      }
      guard access == .authorized else {
        errorMessage = "Allow Reminders access in Settings to show errands in the stay plan."
        return
      }
      lists = remindersClient.lists()
      destination = .remindersListPicker
    } catch { errorMessage = error.localizedDescription }
  }

  func listSelected(_ listID: String) {
    $remindersListID.withLock { $0 = listID }
    destination = nil
  }

  func addButtonTapped() {
    destination = .quickAdd
  }

  func errandAdded(title: String, dueDate: Date?) async {
    do {
      try await remindersClient.add(title, dueDate, selectedListID)
      await task()
    } catch { errorMessage = error.localizedDescription }
  }

  func errandCompleted(_ errand: StayErrand) async {
    do {
      try await remindersClient.complete(errand.id)
      await task()
    } catch { errorMessage = error.localizedDescription }
  }

  func errands(on day: Date, during stay: Stay) -> [StayErrand] {
    let date = Self.newYorkCalendar.startOfDay(for: day)
    return errands.filter { errand in
      guard let dueDate = errand.dueDate else { return false }
      return Self.newYorkCalendar.startOfDay(for: dueDate) == date
        && stay.dayRange(calendar: Self.newYorkCalendar).contains(date)
    }
  }

  func undatedErrands(for stay: Stay, among stays: [Stay], now: Date) -> [StayErrand] {
    guard Self.preferredStay(in: stays, now: now)?.id == stay.id else { return [] }
    return errands.filter { $0.dueDate == nil }
  }

  private static func preferredStay(in stays: [Stay], now: Date) -> Stay? {
    let today = newYorkCalendar.startOfDay(for: now)
    if let current = stays.first(where: { $0.dayRange(calendar: newYorkCalendar).contains(today) }) { return current }
    return stays.filter { newYorkCalendar.startOfDay(for: $0.arrivesOn) > today }
      .sorted { $0.arrivesOn < $1.arrivesOn }.first
  }

  private static var newYorkCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  enum Destination: Identifiable, Equatable {
    case remindersListPicker
    case quickAdd

    var id: String {
      switch self {
      case .remindersListPicker: "reminders-list-picker"
      case .quickAdd: "quick-add"
      }
    }
  }
}
