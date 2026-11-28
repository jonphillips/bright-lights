import Dependencies
import EventKit
import Foundation

struct RemindersList: Equatable, Identifiable, Sendable {
  let id: String
  let title: String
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

private final class RemindersEventStore: @unchecked Sendable {
  let store = EKEventStore()
}

extension RemindersClient: DependencyKey {
  static let liveValue: RemindersClient = {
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
          guard let calendar = box.store.calendar(withIdentifier: listID) else { return [] }
          let predicate = box.store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: [calendar]
          )
          let errands = await withCheckedContinuation { continuation in
            box.store.fetchReminders(matching: predicate) { reminders in
              let values = (reminders ?? []).compactMap { reminder -> StayErrand? in
                let id = reminder.calendarItemIdentifier
                guard !id.isEmpty else { return nil }
                let dueDate = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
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
          guard let calendar = box.store.calendar(withIdentifier: listID) else { return }
          let reminder = EKReminder(eventStore: box.store)
          reminder.title = title
          reminder.calendar = calendar
          if let dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents(
              [.year, .month, .day], from: dueDate
            )
          }
          try box.store.save(reminder, commit: true)
        #endif
      }
    )
  }()

  static let testValue = RemindersClient(
    access: { .notDetermined },
    requestAccess: { true },
    lists: { [] },
    fetch: { _ in [] },
    complete: { _ in },
    add: { _, _, _ in }
  )
}

extension DependencyValues {
  var remindersClient: RemindersClient {
    get { self[RemindersClient.self] }
    set { self[RemindersClient.self] = newValue }
  }
}
