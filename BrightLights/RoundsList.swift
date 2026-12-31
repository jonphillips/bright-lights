import BrightLightsChecking
import BrightLightsSchema
import SQLiteData
import SwiftUI

func captureRoundStatus(needsYou: Int, review: Int) -> String {
  var parts: [String] = []
  if needsYou > 0 { parts.append(needsYou == 1 ? "1 source needs you" : "\(needsYou) sources need you") }
  if review > 0 { parts.append(review == 1 ? "1 event to review" : "\(review) events to review") }
  return parts.isEmpty ? "Nothing needs you" : parts.joined(separator: " · ")
}

struct CaptureSummary: View {
  let stays: [Stay]
  let needsYou: Int
  let review: Int
  let onStays: () -> Void
  let onStart: () -> Void
  let onReview: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      StayRibbonView(stays: stays, onOpen: onStays)
      Text(captureRoundStatus(needsYou: needsYou, review: review))
        .font(.subheadline).foregroundStyle(.secondary)
      HStack {
        Button("Start round · \(needsYou)", action: onStart)
          .buttonStyle(.borderedProminent)
          .disabled(needsYou == 0)
          .accessibilityIdentifier("capture-summary-start-round")
        if review > 0 {
          Button("Review \(review)", action: onReview)
            .buttonStyle(.bordered)
        }
      }
      Spacer()
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("capture-summary")
  }
}

struct RoundsList: View {
  @Environment(BrowserModel.self) private var browser
  @Environment(AppRouter.self) private var router
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(Listing.canonical.order(by: \.startsAt)) private var listings
  let newProjection: NewProjection
  let onSelect: (Source) -> Void
  let onReview: () -> Void

  var body: some View {
    let now = Date.now
    let projection = RoundsProjection(sources: sources, stays: stays, now: now)
    let facts = SourceFacts.make(listings: listings, sources: sources, stays: stays, now: now)
    let header = projection.miniHeader(now: now)
    List {
      StayRibbonView(stays: stays) { router.selection = .stays }
      if newProjection.total > 0 {
        Button(action: onReview) {
          HStack {
            Text(newProjection.total == 1 ? "1 event to review" : "\(newProjection.total) events to review")
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          }
        }
        .accessibilityIdentifier("capture-review-all")
      }
      sourceSection("Needs you", sources: projection.due + projection.notReadingAutomatically, facts: facts, now: now)
      sourceSection("Up to date", sources: projection.upToDate, facts: facts, now: now)
      Section {
        sourceRows(projection.miniReads, facts: facts, now: now)
      } header: {
        Group {
          if header.tone == .warning { StatusNote(.asks, header.text) } else { Text(header.text).foregroundStyle(.secondary) }
        }
        .accessibilityIdentifier("capture-mini-header")
      }
    }
  }

  @ViewBuilder private func sourceSection(
    _ title: String, sources: [Source], facts: [Source.ID: SourceFacts], now: Date
  ) -> some View {
    if !sources.isEmpty {
      Section(title) { sourceRows(sources, facts: facts, now: now) }
    }
  }

  private func sourceRows(_ sources: [Source], facts: [Source.ID: SourceFacts], now: Date) -> some View {
    ForEach(sources) { source in
      let row = Button { onSelect(source) } label: {
        SourceRoundRow(
          source: source, status: SourceStatus(source: source, stays: stays, now: now),
          facts: facts[source.id] ?? SourceFacts(), stays: stays, now: now,
          isCurrent: browser.currentRoundsSource?.id == source.id
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("capture-source-\(source.registryID)")
      if source.mode == .manual {
        row.swipeActions(edge: .trailing) {
          Button { browser.markChecked(source) } label: {
            Label("Mark checked", systemImage: "checkmark")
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

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(source.name).font(.headline)
        Spacer()
        if source.flaggedAt != nil {
          Image(systemName: "flag.fill")
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Flagged source")
        }
        if isCurrent {
          Label("Current", systemImage: "arrow.forward.circle.fill")
            .font(.caption)
            .foregroundStyle(.tint)
            .labelStyle(.iconOnly)
            .accessibilityLabel("Current source")
        }
      }
      SourceStatusDetails(status: status, source: source, facts: facts, stays: stays, now: now, quietWhenReading: true)
    }.padding(.vertical, 3)
  }
}

struct SourceStatusDetails: View {
  let status: SourceStatus
  let source: Source
  let facts: SourceFacts
  let stays: [Stay]
  let now: Date
  var quietWhenReading = false

  var body: some View {
    let line = status.statusLine(source: source, stays: stays, now: now)
    VStack(alignment: .leading, spacing: 3) {
      if !quietWhenReading || !status.isReading {
        Group {
          if line.tone == .warning { StatusNote(.quiet, line.text) } else { Text(line.text) }
        }
        .font(.subheadline)
      }
      Text(facts.line(source: source, status: status, now: now))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}
