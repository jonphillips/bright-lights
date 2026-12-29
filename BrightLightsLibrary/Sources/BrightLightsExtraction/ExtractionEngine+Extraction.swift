import Foundation

extension ExtractionEngine {
  public func extract(
    _ document: PageDocument,
    sourceURL: URL,
    source: SourceDescriptor,
    now: Date = .now
  ) async throws -> ExtractionResult {
    var warnings: [String] = []
    if source.adapter == .atgWhatsOn, Self.hasATGCards(document) {
      return Self.atgEventPages(document, sourceURL: sourceURL, now: now)
    }
    if source.adapter == .spacecraftEvents, Self.hasSpacecraftCards(document) {
      return Self.spacecraftEventPages(document, now: now)
    }
    if let adapter = source.adapter {
      let listings = Self.adapterListings(
        adapter, document: document, sourceURL: sourceURL, source: source
      )
      if !listings.isEmpty { return .init(listings: Self.deduplicated(listings), warnings: warnings) }
      warnings.append("The \(adapter.rawValue) adapter found no usable listings.")
    }

    var jsonLDEvents: [[String: Any]] = []
    do {
      jsonLDEvents = try Self.jsonLDEvents(in: document)
    } catch {
      warnings.append("JSON-LD parsing failed; continuing to the next rung.")
    }
    if !jsonLDEvents.isEmpty {
      let listings = jsonLDEvents.compactMap {
        Self.listing(from: $0, sourceURL: sourceURL, source: source, rung: .jsonLD)
      }
      if !listings.isEmpty { return .init(listings: Self.deduplicated(listings), warnings: warnings) }
      warnings.append("JSON-LD Event data was present but did not contain usable listings.")
    }

    let modelResult = try await extractWithModel(document, sourceURL: sourceURL, source: source, now: now)
    warnings.append(contentsOf: Self.warnings(for: modelResult))
    if modelResult.listings.isEmpty { warnings.append("Model extraction returned no usable listings.") }
    if modelResult.truncatedParts > 0 {
      warnings.append("Model output hit the token limit; some listings may be missing.")
    }
    return .init(listings: Self.deduplicated(modelResult.listings), warnings: warnings, complete: modelResult.complete)
  }
}
