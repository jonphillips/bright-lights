import BrightLightsSchema
import Dependencies
import Sharing
import SQLiteData
import SwiftUI

struct InteractiveListingRow: View {
  let item: WhatsOnItem
  var showsGettingHome = false
  @FetchAll(Person.order(by: \.createdAt)) private var people: [Person]
  @Shared(.currentPersonID) private var currentPersonIDString

  var body: some View {
    NavigationLink { ListingDetailView(item: item) } label: {
      ListingRow(item: item,
        authorName: item.reaction.flatMap { reaction in people.first { $0.id == reaction.authorID }?.displayName },
        isCurrentPerson: item.reaction?.authorID == UUID(uuidString: currentPersonIDString),
        gettingHome: showsGettingHome)
    }
    .modifier(ListingActions(item: item))
  }
}

/// The reactions a listing row offers, in its context menu and its trailing swipe.
struct ListingActions: ViewModifier {
  let item: WhatsOnItem
  @Shared(.currentPersonID) private var currentPersonIDString
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var now
  @State private var errorMessage: String?
  @State private var choosingNight = false

  func body(content: Content) -> some View {
    content
      .contextMenu {
        Button("Interested") { setReaction(.interested) }
        Button("Booked") { book() }
        Button("Pass") { setReaction(.pass) }
        if item.listing.startsAt <= now { Button("Went") { setReaction(.went) } }
        if item.reaction == nil { Button("Clear") { setReaction(.cleared) } }
        else { Button("Remove reaction") { setReaction(.kept) } }
      }
      .swipeActions(edge: .trailing) {
        Button { book() } label: { Label("Booked", systemImage: "ticket") }.tint(.green)
        Button { setReaction(.interested) } label: { Label("Interested", systemImage: "heart") }.tint(.blue)
      }
      .sheet(isPresented: $choosingNight) {
        BookingNightSheet(listing: item.originalListing, selected: item.reaction?.attendsAt) { night in
          setReaction(.booked, night: night, preserveNight: false)
        }
      }
      .alert("Couldn’t save reaction", isPresented: Binding(
        get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
      )) { Button("OK", role: .cancel) { errorMessage = nil } } message: { Text(errorMessage ?? "") }
  }

  private func book() {
    if item.originalListing.closesAt != nil { choosingNight = true }
    else { setReaction(.booked) }
  }

  private func setReaction(_ kind: ReactionKind, night: Date? = nil, preserveNight: Bool = true) {
    let reaction = Reaction(id: UUID(), listingID: item.id, kind: kind, note: item.reaction?.note,
      authorID: UUID(uuidString: currentPersonIDString), updatedAt: now, attendsAt: night)
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, preserveNight: preserveNight, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }
}

struct ListingRow: View {
  let item: WhatsOnItem
  let authorName: String?
  let isCurrentPerson: Bool
  var gettingHome = false
  private var listingDate: String {
    if let close = item.listing.closesAt {
      return "Through " + close.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "America/New_York")!).month(.abbreviated).day())
    }
    if case .day = item.listing.time { return "Time not stated" }
    return nyTime(item.listing.startsAt) + (TimeZone.current.identifier == "America/New_York" ? "" : " ET")
  }
  private var dateLine: some View {
    Text("\(listingDate) · \(item.sourceName)\(item.listing.room.map { " · \($0)" } ?? "")")
      .font(.subheadline).foregroundStyle(.secondary)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(item.listing.title).font(.headline)
        Spacer()
        if let reaction = item.reaction {
          Image(systemName: reactionSymbol(reaction.kind))
          Text(Reaction.attributedTitle(
            kind: reaction.kind,
            authorName: authorName,
            isCurrentPerson: isCurrentPerson
          )).font(.caption).foregroundStyle(.secondary)
        }
      }
      if gettingHome {
        dateLine.modifier(ListingGettingHome(listing: item.listing, style: .row))
      } else {
        dateLine
      }
      if let badge = item.badge { StatusNote(.quiet, badge).font(.caption) }
    }
    .padding(.vertical, 3)
  }
}

private func nyTime(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = TimeZone(identifier: "America/New_York")!
  formatter.timeStyle = .short
  return formatter.string(from: date)
}

private func reactionSymbol(_ reaction: ReactionKind) -> String {
  switch reaction {
  case .kept: "checkmark"
  case .interested: "heart.fill"
  case .booked: "ticket.fill"
  case .went: "checkmark.circle.fill"
  case .pass: "eye.slash"
  case .cleared: "xmark"
  }
}

/// Select a performance within a run. Midnight represents a day with no stated time.
struct BookingNightSheet: View {
  let listing: Listing
  let selected: Date?
  let save: (Date?) -> Void
  @FetchAll private var stays: [Stay]
  @Dependency(\.date.now) private var now
  @Environment(\.dismiss) private var dismiss
  @State private var day: Date = .now
  @State private var hasTime = false
  @State private var time = Date.now

  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private var days: [Date] {
    guard let close = listing.closesAt else { return [] }
    let start = calendar.startOfDay(for: listing.startsAt)
    let end = calendar.startOfDay(for: close)
    return Array(sequence(first: start) { calendar.date(byAdding: .day, value: 1, to: $0) }
      .prefix(while: { $0 <= end }))
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Night") {
          Picker("Day", selection: $day) {
            ForEach(days, id: \.self) { date in
              Text(date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).weekday(.wide).month().day())).tag(date)
            }
          }
          Toggle("Include time", isOn: $hasTime)
          if hasTime {
            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
              .environment(\.timeZone, calendar.timeZone)
          }
        }
        Button("Not sure yet") { save(nil); dismiss() }
      }
      .navigationTitle("Your night")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            let components = calendar.dateComponents([.hour, .minute], from: time)
            let night = hasTime ? calendar.date(bySettingHour: components.hour ?? 0, minute: components.minute ?? 0, second: 0, of: day) ?? day : day
            save(night); dismiss()
          }.disabled(days.isEmpty)
        }
      }
    }
    .onAppear {
      let today = calendar.startOfDay(for: now)
      day = selected.map { calendar.startOfDay(for: $0) }
        ?? days.first(where: { date in date >= today && stays.contains {
          calendar.startOfDay(for: $0.arrivesOn) <= date && StayWindows.lastDay(of: $0, calendar: calendar) >= date
        } }) ?? days.first(where: { $0 >= today }) ?? days.first ?? today
      if let selected, selected != calendar.startOfDay(for: selected) {
        hasTime = true; time = selected
      }
    }
  }
}
