import BrightLightsExtraction
import BrightLightsPlaces
import SwiftUI

struct ListReadReport: Identifiable, Codable, Sendable {
  struct Candidate: Codable, Sendable, Identifiable {
    var id: String { "\(name)|\(address ?? "")" }
    var name: String
    var address: String?
  }

  struct Entry: Codable, Sendable, Identifiable {
    var id = UUID()
    var rank: Int?
    var name: String
    var details: String?
    var blurb: String?
    var address: String?
    var imageURL: String?
    var match: String
    var foundBy: String?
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
  var skippedRanks: [Int]
  var droppedNamelessCount: Int
  var detailsCount: Int
  var blurbCount: Int
  var photosCount: Int
  var photoHosts: [String: Int]
  var matchedCount: Int
  var uncertainCount: Int
  var notFoundCount: Int
  var searchFailedCount: Int
  var modelCalls: Int
  var inputTokens: Int
  var outputTokens: Int
  var throttleRetries: Int
  var readingElapsedSeconds: Double
  var matchingElapsedSeconds: Double
  var elapsedSeconds: Double

  init(extraction: ListExtractionResult, matching: ListMatchingResult,
    readingElapsed: TimeInterval, matchingElapsed: TimeInterval
  ) {
    id = UUID()
    title = extraction.title
    publisher = extraction.publisher
    rung = extraction.rung.rawValue
    warnings = extraction.warnings
    missingRankCount = extraction.entries.filter { $0.rank == nil }.count
    repeatedRanks = extraction.repeatedRanks
    skippedRanks = extraction.skippedRanks
    droppedNamelessCount = extraction.droppedNamelessCount
    detailsCount = extraction.entries.filter { $0.details != nil }.count
    blurbCount = extraction.entries.filter { $0.blurb != nil }.count
    let photoEntries = extraction.entries.compactMap { entry -> URL? in
      guard let value = entry.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
      return URL(string: value)
    }
    photosCount = photoEntries.count
    photoHosts = Dictionary(grouping: photoEntries.compactMap { $0.host?.lowercased() }, by: { $0 })
      .mapValues(\.count)
    modelCalls = extraction.modelCalls
    inputTokens = extraction.inputTokens
    outputTokens = extraction.outputTokens
    throttleRetries = matching.throttleRetries
    readingElapsedSeconds = readingElapsed
    matchingElapsedSeconds = matchingElapsed
    elapsedSeconds = readingElapsed + matchingElapsed
    var matched = 0
    var uncertain = 0
    var notFound = 0
    var searchFailed = 0
    entries = extraction.entries.enumerated().map { index, entry in
      let match = matching.matches.indices.contains(index) ? matching.matches[index] : .notFound
      let foundBy = matching.foundAt.indices.contains(index) ? matching.foundAt[index]?.rawValue : nil
      let state = match.outcome
      let candidates = match.candidates.map { Candidate(name: $0.name, address: $0.address) }
      switch match {
      case .matched:
        matched += 1
      case .uncertain:
        uncertain += 1
      case .notFound:
        notFound += 1
      case .searchFailed:
        searchFailed += 1
      }
      return Entry(rank: entry.rank, name: entry.name, details: entry.details, blurb: entry.blurb,
        address: entry.address, imageURL: entry.imageURL, match: state, foundBy: foundBy, candidates: candidates)
    }
    matchedCount = matched
    uncertainCount = uncertain
    notFoundCount = notFound
    searchFailedCount = searchFailed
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
          LabeledContent("Skipped ranks", value: report.skippedRanks.map(String.init).joined(separator: ", ").ifEmpty("None"))
          LabeledContent("Dropped nameless", value: "\(report.droppedNamelessCount)")
          LabeledContent("Details / blurbs", value: "\(report.detailsCount) / \(report.blurbCount)")
          LabeledContent("Photos", value: "\(report.photosCount)")
          LabeledContent("Photo hosts", value: report.photoHosts.sorted { $0.key < $1.key }
            .map { "\($0.key) · \($0.value)" }.joined(separator: ", ").ifEmpty("None"))
          LabeledContent("Throttle retries", value: "\(report.throttleRetries)")
          LabeledContent("Matched / uncertain / missing / failed", value: "\(report.matchedCount) / \(report.uncertainCount) / \(report.notFoundCount) / \(report.searchFailedCount)")
          LabeledContent("Model calls", value: "\(report.modelCalls)")
          LabeledContent("Tokens in / out", value: "\(report.inputTokens) / \(report.outputTokens)")
          LabeledContent("Reading / matching / total", value: "\(report.readingElapsedSeconds.formatted(.number.precision(.fractionLength(1)))) / \(report.matchingElapsedSeconds.formatted(.number.precision(.fractionLength(1)))) / \(report.elapsedSeconds.formatted(.number.precision(.fractionLength(1)))) s")
        }
        if !report.warnings.isEmpty {
          Section("Warnings") { ForEach(report.warnings, id: \.self) { Text($0) } }
        }
        Section("Entries") {
          ForEach(report.entries) { entry in
            VStack(alignment: .leading, spacing: 4) {
              Text("\(entry.rank.map { "\($0). " } ?? "")\(entry.name)").font(.headline)
              if let details = entry.details { Text(details).font(.subheadline).foregroundStyle(.secondary) }
              if let address = entry.address { Text(address).font(.caption).foregroundStyle(.secondary) }
              if let blurb = entry.blurb { Text(blurb).font(.caption).foregroundStyle(.secondary) }
              Text(entry.match).font(.caption.weight(.semibold))
              if let foundBy = entry.foundBy { Text("Found by: \(foundBy)").font(.caption).foregroundStyle(.secondary) }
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
