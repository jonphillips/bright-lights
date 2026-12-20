import BrightLightsSchema
import Dependencies
import Sharing
import SQLiteData
import SwiftUI

struct ListingActionRow: View {
  let item: WhatsOnItem
  @FetchAll(Person.order(by: \.createdAt)) private var people: [Person]
  @Shared(.currentPersonID) private var currentPersonIDString
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var now
  @State private var error: String?

  var body: some View {
    NavigationLink { ListingDetailView(item: item) } label: {
      ListingRow(
        item: item,
        authorName: item.reaction.flatMap { reaction in people.first { $0.id == reaction.authorID }?.displayName },
        isCurrentPerson: item.reaction?.authorID == UUID(uuidString: currentPersonIDString)
      )
    }
    .contextMenu {
      Button("Interested") { setReaction(.interested) }
      Button("Booked") { setReaction(.booked) }
      Button("Pass") { setReaction(.pass) }
      if item.listing.startsAt <= now { Button("Went") { setReaction(.went) } }
      if item.reaction == nil {
        Button("Clear") { setReaction(.cleared) }
      } else {
        Button("Remove reaction") { setReaction(.kept) }
      }
    }
    .swipeActions(edge: .trailing) {
      Button { setReaction(.booked) } label: { Label("Booked", systemImage: "ticket") }.tint(.green)
      Button { setReaction(.interested) } label: { Label("Interested", systemImage: "heart") }.tint(.blue)
    }
    .alert("Couldn't save reaction", isPresented: Binding(
      get: { error != nil }, set: { if !$0 { error = nil } }
    )) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
  }

  private func setReaction(_ kind: ReactionKind) {
    let reaction = Reaction(
      id: UUID(), listingID: item.id, kind: kind, note: item.reaction?.note,
      authorID: UUID(uuidString: currentPersonIDString), updatedAt: now
    )
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, in: db) } }
      catch { self.error = error.localizedDescription }
    }
  }
}

struct ListingRow: View {
  let item: WhatsOnItem
  let authorName: String?
  let isCurrentPerson: Bool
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
      Text("\(item.listing.closesAt.map { "Through \(nyDate($0))" } ?? nyTime(item.listing.startsAt) + (TimeZone.current.identifier == "America/New_York" ? "" : " ET")) · \(item.sourceName)\(item.listing.room.map { " · \($0)" } ?? "")")
        .font(.subheadline).foregroundStyle(.secondary)
      if let badge = item.badge { Text(badge).font(.caption).foregroundStyle(.orange) }
    }
    .padding(.vertical, 3)
  }
}

private func nyTime(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.timeStyle = .short
  return formatter.string(from: date)
}

private func nyDate(_ date: Date) -> String {
  date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(identifier: "America/New_York")!))
}

private extension Calendar {
  static var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }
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
