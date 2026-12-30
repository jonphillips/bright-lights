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
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var now
  @State private var errorMessage: String?

  var body: some View {
    NavigationLink { ListingDetailView(item: item) } label: {
      ListingRow(item: item,
        authorName: item.reaction.flatMap { reaction in people.first { $0.id == reaction.authorID }?.displayName },
        isCurrentPerson: item.reaction?.authorID == UUID(uuidString: currentPersonIDString),
        gettingHome: showsGettingHome)
    }
    .contextMenu {
      Button("Interested") { setReaction(.interested) }
      Button("Booked") { setReaction(.booked) }
      Button("Pass") { setReaction(.pass) }
      if item.listing.startsAt <= now { Button("Went") { setReaction(.went) } }
      if item.reaction == nil { Button("Clear") { setReaction(.cleared) } }
      else { Button("Remove reaction") { setReaction(.kept) } }
    }
    .swipeActions(edge: .trailing) {
      Button { setReaction(.booked) } label: { Label("Booked", systemImage: "ticket") }.tint(.green)
      Button { setReaction(.interested) } label: { Label("Interested", systemImage: "heart") }.tint(.blue)
    }
    .alert("Couldn't save reaction", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) { Button("OK", role: .cancel) { errorMessage = nil } } message: { Text(errorMessage ?? "") }
  }

  private func setReaction(_ kind: ReactionKind) {
    let reaction = Reaction(id: UUID(), listingID: item.id, kind: kind, note: item.reaction?.note,
      authorID: UUID(uuidString: currentPersonIDString), updatedAt: now)
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, in: db) } }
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
      if let badge = item.badge { Text(badge).font(.caption).foregroundStyle(.orange) }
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
