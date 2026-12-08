import BrightLightsSchema
import BrightLightsPlaces
import Dependencies
import EventKit
import Foundation

struct RemindersList: Equatable, Identifiable, Sendable {
  let id: String
  let title: String
}

enum RemindersClientError: Error, Equatable, LocalizedError {
  case listNotFound

  var errorDescription: String? {
    switch self {
    case .listNotFound: "The selected Reminders list is no longer available. Choose a list again."
    }
  }
}

struct StayErrand: Equatable, Identifiable, Sendable {
  let id: String
  let title: String
  let dueDate: Date?
}

enum RemindersAccess: Equatable, Sendable {
  case notDetermined
  case authorized
  case denied
  case unavailable
}

struct RemindersClient: Sendable {
  var access: @Sendable () -> RemindersAccess
  var requestAccess: @Sendable () async throws -> Bool
  var lists: @Sendable () -> [RemindersList]
  var fetch: @Sendable (_ listID: String) async throws -> [StayErrand]
  var complete: @Sendable (_ reminderID: String) async throws -> Void
  var add: @Sendable (_ title: String, _ dueDate: Date?, _ listID: String) async throws -> Void
}

struct BookingCalendar: Equatable, Identifiable, Sendable {
  let id: String
  let title: String
}

struct BookingCalendarEventRecord: Equatable, Sendable {
  let identifier: String
  let calendarID: String
  let title: String
  let startsAt: Date
  let endsAt: Date
  let url: URL?
  let notes: String?
}

struct BookingCalendarClient: Sendable {
  var access: @Sendable () -> RemindersAccess
  var requestAccess: @Sendable () async throws -> Bool
  var calendars: @Sendable () -> [BookingCalendar]
  var event: @Sendable (_ identifier: String) -> BookingCalendarEventRecord?
  var save: @Sendable (_ event: BookingCalendarEvent, _ calendarID: String, _ identifier: String?) throws -> String
  var remove: @Sendable (_ identifier: String) throws -> Void
}

private final class BookingCalendarEventStore: @unchecked Sendable {
  let store = EKEventStore()
}

private final class RemindersEventStore: @unchecked Sendable {
  let store = EKEventStore()
}

extension RemindersClient: DependencyKey {
  static var liveValue: RemindersClient {
    let box = RemindersEventStore()
    return RemindersClient(
      access: {
        #if os(iOS)
          switch EKEventStore.authorizationStatus(for: .reminder) {
          case .fullAccess, .authorized: .authorized
          case .notDetermined: .notDetermined
          case .denied, .restricted, .writeOnly: .denied
          @unknown default: .denied
          }
        #else
          .unavailable
        #endif
      },
      requestAccess: {
        #if os(iOS)
          try await box.store.requestFullAccessToReminders()
        #else
          false
        #endif
      },
      lists: {
        #if os(iOS)
          box.store.calendars(for: .reminder).map {
            RemindersList(id: $0.calendarIdentifier, title: $0.title)
          }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        #else
          []
        #endif
      },
      fetch: { listID in
        #if os(iOS)
          guard let list = box.store.calendar(withIdentifier: listID) else {
            throw RemindersClientError.listNotFound
          }
          let predicate = box.store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: [list]
          )
          let errands = await withCheckedContinuation { continuation in
            box.store.fetchReminders(matching: predicate) { reminders in
              let values = (reminders ?? []).compactMap { reminder -> StayErrand? in
                let id = reminder.calendarItemIdentifier
                guard !id.isEmpty else { return nil }
                let dueDate = reminder.dueDateComponents.flatMap(ErrandPlacement.dateOnly(from:))
                return StayErrand(id: id, title: reminder.title ?? "Untitled errand", dueDate: dueDate)
              }
              continuation.resume(returning: values)
            }
          }
          return errands.sorted {
            switch ($0.dueDate, $1.dueDate) {
            case let (lhs?, rhs?): lhs == rhs ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending : lhs < rhs
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
          }
        #else
          []
        #endif
      },
      complete: { reminderID in
        #if os(iOS)
          guard let reminder = box.store.calendarItem(withIdentifier: reminderID) as? EKReminder else { return }
          reminder.isCompleted = true
          reminder.completionDate = .now
          try box.store.save(reminder, commit: true)
        #endif
      },
      add: { title, dueDate, listID in
        #if os(iOS)
          guard let calendar = box.store.calendar(withIdentifier: listID) else {
            throw RemindersClientError.listNotFound
          }
          let reminder = EKReminder(eventStore: box.store)
          reminder.title = title
          reminder.calendar = calendar
          if let dueDate {
            reminder.dueDateComponents = ErrandPlacement.dateOnlyComponents(from: dueDate)
          }
          try box.store.save(reminder, commit: true)
        #endif
      }
    )
  }

  static let testValue = RemindersClient(
    access: { unimplemented("RemindersClient.access", placeholder: .denied) },
    requestAccess: { unimplemented("RemindersClient.requestAccess", placeholder: false) },
    lists: { unimplemented("RemindersClient.lists", placeholder: []) },
    fetch: { _ in unimplemented("RemindersClient.fetch", placeholder: []) },
    complete: { _ in unimplemented("RemindersClient.complete") },
    add: { _, _, _ in unimplemented("RemindersClient.add") }
  )
}

extension BookingCalendarClient: DependencyKey {
  static var liveValue: BookingCalendarClient {
    let box = BookingCalendarEventStore()
    return BookingCalendarClient(
      access: {
        #if os(iOS)
          switch EKEventStore.authorizationStatus(for: .event) {
          case .fullAccess, .authorized: .authorized
          case .notDetermined: .notDetermined
          case .denied, .restricted, .writeOnly: .denied
          @unknown default: .denied
          }
        #else
          .unavailable
        #endif
      },
      requestAccess: {
        #if os(iOS)
          try await box.store.requestFullAccessToEvents()
        #else
          false
        #endif
      },
      calendars: {
        #if os(iOS)
          box.store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { BookingCalendar(id: $0.calendarIdentifier, title: $0.title) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        #else
          []
        #endif
      },
      event: { identifier in
        #if os(iOS)
          guard let event = box.store.calendarItem(withIdentifier: identifier) as? EKEvent else { return nil }
          return BookingCalendarEventRecord(identifier: identifier, calendarID: event.calendar.calendarIdentifier,
            title: event.title, startsAt: event.startDate,
            endsAt: event.endDate, url: event.url, notes: event.notes)
        #else
          nil
        #endif
      },
      save: { desired, calendarID, identifier in
        #if os(iOS)
          guard let calendar = box.store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
            throw BookingCalendarClientError.calendarUnavailable
          }
          let event = identifier.flatMap { box.store.calendarItem(withIdentifier: $0) as? EKEvent } ?? EKEvent(eventStore: box.store)
          event.calendar = calendar
          event.title = desired.title
          event.startDate = desired.startsAt
          event.endDate = desired.endsAt
          event.url = desired.url
          event.notes = desired.notes
          event.alarms = [
            EKAlarm(relativeOffset: -BookingCalendarPlan.earlyAlert),
            EKAlarm(relativeOffset: 0)
          ]
          try box.store.save(event, span: .thisEvent, commit: true)
          guard let savedIdentifier = event.eventIdentifier else { throw BookingCalendarClientError.missingIdentifier }
          return savedIdentifier
        #else
          throw BookingCalendarClientError.unavailable
        #endif
      },
      remove: { identifier in
        #if os(iOS)
          guard let event = box.store.calendarItem(withIdentifier: identifier) as? EKEvent else { return }
          try box.store.remove(event, span: .thisEvent, commit: true)
        #else
          throw BookingCalendarClientError.unavailable
        #endif
      }
    )
  }

  static let testValue = BookingCalendarClient(
    access: { .notDetermined }, requestAccess: { false }, calendars: { [] }, event: { _ in nil },
    save: { _, _, _ in throw BookingCalendarClientError.unavailable }, remove: { _ in throw BookingCalendarClientError.unavailable }
  )
}

enum BookingCalendarClientError: Error, LocalizedError {
  case unavailable
  case calendarUnavailable
  case missingIdentifier

  var errorDescription: String? {
    switch self {
    case .unavailable: "Calendar access is unavailable on this device."
    case .calendarUnavailable: "The selected calendar is no longer writable. Choose another calendar."
    case .missingIdentifier: "The calendar did not return an event identifier."
    }
  }
}

extension DependencyValues {
  var bookingCalendarClient: BookingCalendarClient {
    get { self[BookingCalendarClient.self] }
    set { self[BookingCalendarClient.self] = newValue }
  }
}

struct BookingCalendarReconciler {
  var client: BookingCalendarClient

  func reconcile(events: [BookingCalendarEvent], calendarID: String, now: Date,
    storedIdentifiers: inout [String: String]) throws {
    var storedEvents: [String: BookingCalendarStoredEvent] = [:]
    for identifier in Set(storedIdentifiers.values) where !identifier.isEmpty {
      if let event = client.event(identifier) {
        storedEvents[identifier] = BookingCalendarStoredEvent(identifier: identifier, calendarID: event.calendarID,
          title: event.title, startsAt: event.startsAt, endsAt: event.endsAt, url: event.url, notes: event.notes)
      }
    }
    let plan = BookingCalendarReconciliationPlan.make(
      desired: events, storedIdentifiers: storedIdentifiers, storedEvents: storedEvents, calendarID: calendarID, now: now
    )
    for (openingID, identifier) in plan.identifiers where identifier.isEmpty {
      storedIdentifiers[openingID] = ""
    }
    for mutation in plan.mutations {
      switch mutation {
      case let .create(openingID, event):
        storedIdentifiers[openingID] = try client.save(event, calendarID, nil)
      case let .update(openingID, identifier, event):
        storedIdentifiers[openingID] = try client.save(event, calendarID, identifier)
      case let .remove(openingID, identifier):
        try client.remove(identifier)
        storedIdentifiers.removeValue(forKey: openingID)
      }
    }
  }
}

extension DependencyValues {
  var remindersClient: RemindersClient {
    get { self[RemindersClient.self] }
    set { self[RemindersClient.self] = newValue }
  }
}
