import BrightLightsChecking
import BrightLightsSchema
import SQLiteData
import SwiftUI

struct RoundsList: View {
  @Environment(BrowserModel.self) private var browser
  @Environment(AppRouter.self) private var router
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  let newProjection: NewProjection
  let onSelect: (Source) -> Void
  let onReview: (Source) -> Void

  private var projection: RoundsProjection { RoundsProjection(sources: sources, stays: stays, now: .now) }

  var body: some View {
    List {
      StayRibbonView(stays: stays) { router.selection = .stays }
      sourceSection("Ready to review", sources: newProjection.groups.map(\.source), ready: true)
      let readyIDs = Set(newProjection.groups.map(\.source.id))
      sourceSection("Due", sources: projection.due.filter { !readyIDs.contains($0.id) })
      sourceSection("Not reading automatically", sources: projection.notReadingAutomatically.filter { !readyIDs.contains($0.id) })
      sourceSection("Up to date", sources: projection.upToDate.filter { !readyIDs.contains($0.id) })
    }
  }

  @ViewBuilder private func sourceSection(_ title: String, sources: [Source], ready: Bool = false) -> some View {
    if !sources.isEmpty {
      Section(title) {
        ForEach(sources) { source in
          Button { ready ? onReview(source) : onSelect(source) } label: {
            SourceRoundRow(source: source, isCurrent: browser.currentRoundsSource?.id == source.id,
              reviewCount: ready ? newProjection.count(for: source.id) : nil)
              .frame(maxWidth: .infinity, alignment: .leading)
              .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .swipeActions(edge: .trailing) {
            Button { browser.markChecked(source) } label: {
              Label("Mark as checked", systemImage: "checkmark")
            }.tint(.blue)
          }
        }
      }
    }
  }
}

private struct SourceRoundRow: View {
  let source: Source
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
      Text("\(source.lastCheckedAt.map { $0.formatted(.relative(presentation: .named)) + " ago" } ?? "never") · \(source.lastListingCount.map(String.init) ?? "—") listings")
        .font(.caption).foregroundStyle(.secondary)
      if source.needsManualLook, let note = source.lastCheckNote {
        Text(note).font(.caption).foregroundStyle(.orange)
      }
    }.padding(.vertical, 3)
  }
}
