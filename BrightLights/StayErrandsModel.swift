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
  var selectedListName: String? { lists.first(where: { $0.id == selectedListID })?.title }
  var shouldOfferSetup: Bool { selectedListID.isEmpty || access != .authorized }

  func task() async {
    access = remindersClient.access()
    if access == .authorized { lists = remindersClient.lists() }
    let listID = selectedListID
    guard access == .authorized, !listID.isEmpty else {
      errands = []
      return
    }
    do {
      let fetchedErrands = try await remindersClient.fetch(listID)
      guard selectedListID == listID else { return }
      errands = fetchedErrands
    }
    catch { handle(error, listID: listID) }
  }

  func refreshLists() {
    access = remindersClient.access()
    lists = access == .authorized ? remindersClient.lists() : []
  }

  func setupButtonTapped() async {
    if await prepareRemindersListPicker() { destination = .remindersListPicker }
  }

  func prepareRemindersListPicker() async -> Bool {
    do {
      access = remindersClient.access()
      if access == .notDetermined {
        access = try await remindersClient.requestAccess() ? .authorized : .denied
      }
      guard access == .authorized else {
        errorMessage = "Allow Reminders access in Settings to show errands in the stay plan."
        return false
      }
      lists = remindersClient.lists()
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }

  func listSelected(_ listID: String) {
    $remindersListID.withLock { $0 = listID }
    destination = nil
  }

  func addButtonTapped() {
    destination = .quickAdd
  }

  func errandAdded(title: String, dueDate: Date?) async {
    let listID = selectedListID
    do {
      try await remindersClient.add(title, dueDate, listID)
      await task()
    } catch { handle(error, listID: listID) }
  }

  func errandCompleted(_ errand: StayErrand) async {
    do {
      try await remindersClient.complete(errand.id)
      await task()
    } catch { errorMessage = error.localizedDescription }
  }

  func errands(on day: Date, during stay: Stay, among stays: [Stay], now: Date) -> [StayErrand] {
    let date = Self.newYorkCalendar.startOfDay(for: day)
    let ranges = Self.dayRanges(for: stays)
    return errands.filter { errand in
      guard let dueDate = errand.dueDate else { return false }
      return Self.newYorkCalendar.startOfDay(for: dueDate) == date
        && ErrandPlacement.stayIDs(
          dueDate: dueDate, among: ranges, now: now, calendar: Self.newYorkCalendar
        ).contains(stay.id)
    }
  }

  func undatedErrands(for stay: Stay, among stays: [Stay], now: Date) -> [StayErrand] {
    let ranges = Self.dayRanges(for: stays)
    guard ErrandPlacement.stayIDs(dueDate: nil, among: ranges, now: now, calendar: Self.newYorkCalendar)
      .contains(stay.id)
    else { return [] }
    return errands.filter { $0.dueDate == nil }
  }

  private static func dayRanges(for stays: [Stay]) -> [StayDayRange] {
    stays.map { StayDayRange(stayID: $0.id, days: $0.dayRange(calendar: newYorkCalendar)) }
  }

  private func handle(_ error: Error, listID: String? = nil) {
    if let clientError = error as? RemindersClientError, clientError == .listNotFound {
      guard listID.map({ selectedListID == $0 }) ?? true else { return }
      $remindersListID.withLock { $0 = "" }
      errands = []
      errorMessage = clientError.localizedDescription
    } else {
      errorMessage = error.localizedDescription
    }
  }

  private static let newYorkCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }()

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
