import Foundation

extension ExtractionEngine {
  public func extract(
    _ document: PageDocument,
    sourceURL: URL,
    source: SourceDescriptor,
    now: Date = .now
  ) async throws -> ExtractionResult {
    var warnings: [String] = []
    if let pages = Self.eventCalendar(document, sourceURL: sourceURL, adapter: source.adapter, now: now) {
      return pages
    }
    if let adapter = source.adapter {
      let listings = Self.adapterListings(
        adapter, document: document, sourceURL: sourceURL, source: source
      )
      if !listings.isEmpty { return .init(listings: Self.deduplicated(listings, sourceID: source.id), warnings: warnings) }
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
      if !listings.isEmpty { return .init(listings: Self.deduplicated(listings, sourceID: source.id), warnings: warnings) }
      warnings.append("JSON-LD Event data was present but did not contain usable listings.")
    }

    let modelResult = try await extractWithModel(document, sourceURL: sourceURL, source: source, now: now)
    warnings.append(contentsOf: Self.warnings(for: modelResult))
    if modelResult.listings.isEmpty { warnings.append("Model extraction returned no usable listings.") }
    if modelResult.truncatedParts > 0 {
      warnings.append("Model output hit the token limit; some listings may be missing.")
    }
    return .init(listings: Self.deduplicated(modelResult.listings, sourceID: source.id), warnings: warnings, complete: modelResult.complete)
  }
}

extension ExtractionEngine {
  static func eventCalendar(_ document: PageDocument, sourceURL: URL, adapter: SourceDescriptor.Adapter?, now: Date)
    -> ExtractionResult?
  {
    guard let adapter, adapter.returnsEventPages else { return nil }
    switch adapter {
    case .atgWhatsOn:
      return hasATGCards(document) ? atgEventPages(document, sourceURL: sourceURL, now: now) : nil
    case .spacecraftEvents:
      return hasSpacecraftCards(document) ? spacecraftEventPages(document, now: now) : nil
    default:
      return nil
    }
  }
}
