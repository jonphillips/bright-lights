import BrightLightsExtraction
import BrightLightsPlaces
import SwiftUI

struct ListReadReport: Identifiable, Codable, Sendable {
  struct Candidate: Codable, Sendable, Identifiable {
    var id: String { "\(name)|\(address ?? "")" }
    var name: String
    var address: String?
  }

  struct Entry: Codable, Sendable {
    var rank: Int?
    var name: String
    var details: String?
    var blurb: String?
    var imageURL: String?
    var match: String
    var candidates: [Candidate]
  }

  var id: UUID
  var title: String?
  var publisher: String?
  var rung: String
  var entries: [Entry]
  var warnings: [String]
  var missingRankCount: Int
  var repeatedRanks: [Int]
  var detailsCount: Int
  var blurbCount: Int
  var matchedCount: Int
  var uncertainCount: Int
  var notFoundCount: Int
  var modelCalls: Int
  var inputTokens: Int
  var outputTokens: Int
  var elapsedSeconds: Double

  init(extraction: ListExtractionResult, matches: [ListMatch], elapsed: TimeInterval) {
    id = UUID()
    title = extraction.title
    publisher = extraction.publisher
    rung = extraction.rung.rawValue
    warnings = extraction.warnings
    missingRankCount = extraction.entries.filter { $0.rank == nil }.count
    let ranks = extraction.entries.compactMap(\.rank)
    repeatedRanks = Dictionary(grouping: ranks, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
    detailsCount = extraction.entries.filter { $0.details != nil }.count
    blurbCount = extraction.entries.filter { $0.blurb != nil }.count
    modelCalls = extraction.modelCalls
    inputTokens = extraction.inputTokens
    outputTokens = extraction.outputTokens
    elapsedSeconds = elapsed
    var matched = 0
    var uncertain = 0
    var notFound = 0
    entries = extraction.entries.enumerated().map { index, entry in
      let match = matches.indices.contains(index) ? matches[index] : .notFound
      let state = match.outcome
      let candidates = match.candidates.map { Candidate(name: $0.name, address: $0.address) }
      switch match {
      case .matched:
        matched += 1
      case .uncertain:
        uncertain += 1
      case .notFound:
        notFound += 1
      }
      return Entry(rank: entry.rank, name: entry.name, details: entry.details, blurb: entry.blurb,
        imageURL: entry.imageURL, match: state, candidates: candidates)
    }
    matchedCount = matched
    uncertainCount = uncertain
    notFoundCount = notFound
  }

  var json: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
  }

}

struct ListReadReportView: View {
  let report: ListReadReport

  var body: some View {
    NavigationStack {
      List {
        Section {
          LabeledContent("Title", value: report.title ?? "Not found")
          LabeledContent("Publisher", value: report.publisher ?? "Not found")
          LabeledContent("Rung", value: report.rung)
          LabeledContent("Entries", value: "\(report.entries.count)")
          LabeledContent("Ranked", value: "\(report.entries.count - report.missingRankCount)")
          LabeledContent("Missing rank", value: "\(report.missingRankCount)")
          LabeledContent("Repeated ranks", value: report.repeatedRanks.map(String.init).joined(separator: ", ").ifEmpty("None"))
          LabeledContent("Details / blurbs", value: "\(report.detailsCount) / \(report.blurbCount)")
          LabeledContent("Matched / uncertain / not found", value: "\(report.matchedCount) / \(report.uncertainCount) / \(report.notFoundCount)")
          LabeledContent("Model calls", value: "\(report.modelCalls)")
          LabeledContent("Tokens in / out", value: "\(report.inputTokens) / \(report.outputTokens)")
          LabeledContent("Time", value: report.elapsedSeconds.formatted(.number.precision(.fractionLength(1))) + " s")
        }
        if !report.warnings.isEmpty {
          Section("Warnings") { ForEach(report.warnings, id: \.self) { Text($0) } }
        }
        Section("Entries") {
          ForEach(Array(report.entries.enumerated()), id: \.offset) { _, entry in
            VStack(alignment: .leading, spacing: 4) {
              Text("\(entry.rank.map { "\($0). " } ?? "")\(entry.name)").font(.headline)
              if let details = entry.details { Text(details).font(.subheadline).foregroundStyle(.secondary) }
              if let blurb = entry.blurb { Text(blurb).font(.caption).foregroundStyle(.secondary) }
              Text(entry.match).font(.caption.weight(.semibold))
              ForEach(entry.candidates) { candidate in
                Text(candidate.name + (candidate.address.map { " · \($0)" } ?? ""))
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      .navigationTitle("List read report")
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { ShareLink(item: report.json) { Label("Share", systemImage: "square.and.arrow.up") } }
      }
    }
  }
}

private extension String {
  func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
