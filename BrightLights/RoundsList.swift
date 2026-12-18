import BrightLightsChecking
import BrightLightsSchema
import SQLiteData
import SwiftUI

struct RoundsList: View {
  @Environment(BrowserModel.self) private var browser
  @Environment(AppRouter.self) private var router
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(Listing.canonical.order(by: \.startsAt)) private var listings
  let newProjection: NewProjection
  let onSelect: (Source) -> Void
  let onReview: (Source) -> Void

  var body: some View {
    let now = Date.now
    let projection = RoundsProjection(sources: sources, stays: stays, now: now)
    let facts = SourceFacts.make(listings: listings, sources: sources, stays: stays, now: now)
    let readyIDs = Set(newProjection.groups.map(\.source.id))
    let header = projection.miniHeader(now: now)
    List {
      StayRibbonView(stays: stays) { router.selection = .stays }
      sourceSection("Ready to review", sources: newProjection.groups.map(\.source), facts: facts, now: now, ready: true)
      sourceSection("Needs you", sources: (projection.due + projection.notReadingAutomatically)
        .filter { !readyIDs.contains($0.id) }, facts: facts, now: now)
      sourceSection("Up to date", sources: projection.upToDate.filter { !readyIDs.contains($0.id) }, facts: facts, now: now)
      Section {
        sourceRows(projection.miniReads.filter { !readyIDs.contains($0.id) }, facts: facts, now: now)
      } header: {
        Text(header.text).foregroundStyle(header.tone == .warning ? Color.orange : Color.secondary)
          .accessibilityIdentifier("capture-mini-header")
      }
    }
  }

  @ViewBuilder private func sourceSection(
    _ title: String, sources: [Source], facts: [Source.ID: SourceFacts], now: Date, ready: Bool = false
  ) -> some View {
    if !sources.isEmpty {
      Section(title) {
        sourceRows(sources, facts: facts, now: now, ready: ready)
      }
    }
  }

  private func sourceRows(
    _ sources: [Source], facts: [Source.ID: SourceFacts], now: Date, ready: Bool = false
  ) -> some View {
    ForEach(sources) { source in
      let row = Button { ready ? onReview(source) : onSelect(source) } label: {
        SourceRoundRow(
          source: source, status: SourceStatus(source: source, stays: stays, now: now),
          facts: facts[source.id] ?? SourceFacts(), stays: stays, now: now,
          isCurrent: browser.currentRoundsSource?.id == source.id,
          reviewCount: ready ? newProjection.count(for: source.id) : nil
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("capture-source-\(source.registryID)")
      if source.mode == .manual {
        row.swipeActions(edge: .trailing) {
          Button { browser.markChecked(source) } label: {
            Label("Mark as checked", systemImage: "checkmark")
          }.tint(.blue)
        }
      } else {
        row
      }
    }
  }
}

private struct SourceRoundRow: View {
  let source: Source
  let status: SourceStatus
  let facts: SourceFacts
  let stays: [Stay]
  let now: Date
  let isCurrent: Bool
  let reviewCount: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(source.name).font(.headline)
        Spacer()
        if source.flaggedAt != nil {
          Image(systemName: "flag.fill")
            .font(.caption)
            .foregroundStyle(.orange)
            .accessibilityLabel("Flagged source")
        }
        if isCurrent {
          Label("Current", systemImage: "arrow.forward.circle.fill")
            .font(.caption)
            .foregroundStyle(.tint)
            .labelStyle(.iconOnly)
            .accessibilityLabel("Current source")
        }
        if let reviewCount {
          Text("\(reviewCount) to review")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Color.accentColor.opacity(0.14), in: Capsule())
            .foregroundStyle(Color.accentColor)
        }
      }
      SourceStatusDetails(status: status, source: source, facts: facts, stays: stays, now: now)
    }.padding(.vertical, 3)
  }
}

struct SourceStatusDetails: View {
  let status: SourceStatus
  let source: Source
  let facts: SourceFacts
  let stays: [Stay]
  let now: Date

  var body: some View {
    let line = status.statusLine(source: source, stays: stays, now: now)
    VStack(alignment: .leading, spacing: 3) {
      Text(line.text)
        .font(.subheadline)
        .foregroundStyle(line.tone == .warning ? Color.orange : Color.primary)
      Text(facts.line(source: source, now: now))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}
