import BrightLightsExtraction
import BrightLightsSchema
import Foundation
import SQLiteData

private struct EventCalendar {
  var links: [EventPageLink]
  var detail: SourceDetailPages
  var complete: Bool
  var warnings: [String]
}

private struct KnownEventPages {
  var days: [String: Date] = [:]
  var originalKeys: [String: String] = [:]
  var storedKeys: Set<String> = []
  var needsDetail: Set<String> = []
  var ends: [String: Date] = [:]
}

private struct ReadEventPages {
  var listings: [ExtractedListing] = []
  var pagesRead = 1
  var emptyPages = 0
}

extension SourceChecker {
  func checkEventCalendar(
    _ source: Source, in database: any DatabaseWriter, now: Date, pacer: PassPacer, startedAt: Date
  ) async throws -> SourceCheckReport {
    var calendar = try await loadEventCalendar(source, now: now, pacer: pacer)
    let known = try await knownEventPages(source, in: database)
    let selected = Self.selectedEventPages(calendar.links, knownDays: known.days, needsDetail: known.needsDetail, knownEnds: known.ends, sourceID: source.registryID,
      now: now, limit: calendar.detail.maxPerPass)
    let eligible = Self.selectedEventPages(calendar.links, knownDays: known.days, needsDetail: known.needsDetail, knownEnds: known.ends, sourceID: source.registryID,
      now: now, limit: calendar.links.count)
    if eligible.count > selected.count { calendar.warnings.append("\(eligible.count - selected.count) event pages left for the next pass") }
    let keys = Set(calendar.links.map { $0.stableKey(sourceID: source.registryID) })
    let seenKeys = keys.union(keys.compactMap { known.originalKeys[$0] })
    let read = try await readEventPages(selected, source: source, hosts: calendar.detail.hosts, known: known, pacer: pacer)
    if read.emptyPages > 0 { calendar.warnings.append("\(read.emptyPages) linked pages yielded no listing") }
    let note = String(calendar.warnings.joined(separator: "; ").prefix(Source.checkNoteCharacterLimit))
    let readKeys = Set(read.listings.map(\.stableKey))
    let listingCount = readKeys.union(seenKeys.intersection(known.storedKeys)).count
    let counts = try await recordSuccess(read.listings, source: source, complete: calendar.complete, database: database,
      now: now, contentHash: nil, note: note, seenKeys: seenKeys, listingCount: listingCount)
    return SourceCheckReport(sourceID: source.id, outcome: .succeeded, listingCount: listingCount,
      pagesRead: read.pagesRead, rungs: read.listings.isEmpty ? [] : [.jsonLD], modelCalls: 0, note: Self.reconciliationNote(note, counts: counts, found: listingCount),
      rowsWritten: counts.written, newListings: counts.new, changedListings: counts.changed,
      markedMissing: counts.markedMissing, heldBack: counts.heldBack, complete: calendar.complete, unchanged: false, durationSeconds: elapsedSeconds(since: startedAt))
  }

  private func loadEventCalendar(_ source: Source, now: Date, pacer: PassPacer) async throws -> EventCalendar {
    guard let options = Source.checkingOptions(for: source.registryID),
      let detail = options.detailPages, detail.maxPerPass > 0,
      let url = URL(string: source.feedURL ?? source.pageURL)
    else { throw SourceCheckError.fetchFailed("Missing calendar checker configuration") }

    let script = options.captureHelper.flatMap {
      CaptureHelper.script(named: $0, maxSteps: options.captureHelperMaxSteps)
    }
    // A helper that's named but unknown would leave a part-loaded calendar reading as complete.
    if options.captureHelper != nil, script == nil {
      throw SourceCheckError.fetchFailed("Missing calendar checker configuration")
    }
    let calendarPage = try await allowedFetch(url, render: source.method == "rendered_scrape",
      script: script, requireRobots: true, pacer: pacer)
    try Self.validatePage(calendarPage)
    let helper = CaptureHelperReport(json: calendarPage.scriptResult)
    if helper?.stop == .challenge { throw SourceCheckError.challenge("The calendar showed a bot challenge") }
    let document = PageDocument.html(calendarPage.document)
    let extraction: ExtractionResult
    if source.extractionDescriptor.adapter == .atgWhatsOn {
      extraction = ExtractionEngine.atgEventPages(document, sourceURL: calendarPage.effectiveURL, now: now)
    } else {
      extraction = ExtractionEngine.spacecraftEventPages(document, now: now)
    }
    var warnings = extraction.warnings
    var complete = extraction.complete
    if script != nil {
      if let helper {
        warnings.insert("capture \(helper.stop.rawValue): \(helper.steps) steps, \(helper.items) cards", at: 0)
      } else {
        warnings.insert("capture helper failed; using the rendered page", at: 0)
      }
      complete = helper?.stop == .done && helper?.items == extraction.eventPages.count && extraction.complete
      if helper?.stop == .done && helper?.items != extraction.eventPages.count {
        warnings.append("calendar card count differs from extracted links")
      }
    }

    var links: [EventPageLink] = []
    var seenURLs = Set<URL>()
    var rejected = 0
    for link in extraction.eventPages {
      guard Self.allowsDetailURL(link.url, hosts: detail.hosts) else { rejected += 1; complete = false; continue }
      if seenURLs.insert(link.url).inserted { links.append(link) }
    }
    if rejected > 0 { warnings.append("Dropped \(rejected) event pages on undeclared hosts") }
    return EventCalendar(links: links, detail: detail, complete: complete, warnings: warnings)
  }

  private func knownEventPages(_ source: Source, in database: any DatabaseWriter) async throws -> KnownEventPages {
    let sourceID = source.id
    let rows: [Listing] = try await database.read { db in
      try Listing.where { $0.sourceID.eq(sourceID) }.fetchAll(db)
    }
    var known = KnownEventPages(storedKeys: Set(rows.map(\.stableKey)))
    let prefix = "\(source.registryID):"
    let keyed: [(key: String, row: Listing)] = rows.compactMap { row in
      guard row.stableKey.hasPrefix(prefix), let oldURL = URL(string: String(row.stableKey.dropFirst(prefix.count))),
        oldURL.host != nil else { return nil }
      return (EventPageLink(url: oldURL, day: row.startsAt, title: row.title).stableKey(sourceID: source.registryID), row)
    }
    // One event can have several rows (a browser capture once kept `?aff=`). The row already on the
    // canonical key wins, then one still listed, then the oldest, so a page read updates the row
    // that carries the household's reactions.
    let ranked = keyed.sorted { lhs, rhs in
      let left = (lhs.row.stableKey == lhs.key ? 0 : 1, lhs.row.status == .missing ? 1 : 0)
      let right = (rhs.row.stableKey == rhs.key ? 0 : 1, rhs.row.status == .missing ? 1 : 0)
      if left != right { return left < right }
      if lhs.row.firstSeenAt != rhs.row.firstSeenAt { return lhs.row.firstSeenAt < rhs.row.firstSeenAt }
      return lhs.row.id.uuidString < rhs.row.id.uuidString
    }
    for (key, row) in ranked where known.originalKeys[key] == nil {
      known.originalKeys[key] = row.stableKey
      if row.status != .missing {
        known.days[key] = row.startsAt
        if source.extractionDescriptor.adapter == .atgWhatsOn { known.ends[key] = row.closesAt }
        if source.extractionDescriptor.adapter == .atgWhatsOn, row.rung != .jsonLD { known.needsDetail.insert(key) }
      }
    }
    return known
  }

  private func readEventPages(
    _ selected: [EventPageLink], source: Source, hosts: [String], known: KnownEventPages, pacer: PassPacer
  ) async throws -> ReadEventPages {
    var result = ReadEventPages()
    var descriptor = source.extractionDescriptor
    descriptor.adapter = nil
    let engine = ExtractionEngine()
    for link in selected {
      try Task.checkCancellation()
      do {
        let page = try await allowedFetch(link.url, render: false, requireRobots: true, pacer: pacer)
        result.pagesRead += 1
        guard Self.allowsDetailURL(page.effectiveURL, hosts: hosts) else { result.emptyPages += 1; continue }
        try Self.validatePage(page)
        let key = link.stableKey(sourceID: source.registryID)
        guard var listing = engine.deterministicListings(.html(page.document), sourceURL: page.effectiveURL,
          source: descriptor).first(where: { $0.stableKey == key })
        else { result.emptyPages += 1; continue }
        if let lastDay = link.lastDay { listing.time = .run(opens: link.day, closes: lastDay) }
        listing.stableKey = known.originalKeys[key] ?? key
        result.listings.append(listing)
      } catch let error as SourceCheckError {
        if case .challenge = error { throw PaginatedFetchError(note: error.localizedDescription, pagesRead: result.pagesRead) }
        result.emptyPages += 1
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        result.emptyPages += 1
      }
    }
    return result
  }

  static func selectedEventPages(
    _ links: [EventPageLink], knownDays: [String: Date], needsDetail: Set<String> = [], knownEnds: [String: Date] = [:], sourceID: String, now: Date, limit: Int
  ) -> [EventPageLink] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    let end = calendar.date(byAdding: .day, value: 7, to: today) ?? today
    let ranked: [(EventPageLink, Int)] = links.compactMap { link in
      let key = link.stableKey(sourceID: sourceID)
      guard let stored = knownDays[key], !needsDetail.contains(key) else { return (link, 0) }
      if !calendar.isDate(stored, inSameDayAs: link.day) { return (link, 1) }
      let storedEnd = knownEnds[key].map { calendar.startOfDay(for: $0) }
      if storedEnd != link.lastDay { return (link, 1) }
      if link.day >= today && link.day <= end { return (link, 2) }
      return nil
    }
    return ranked.sorted {
      if $0.1 != $1.1 { return $0.1 < $1.1 }
      if $0.0.day != $1.0.day { return $0.0.day < $1.0.day }
      return $0.0.url.absoluteString < $1.0.url.absoluteString
    }.prefix(max(0, limit)).map(\.0)
  }

  private static func allowsDetailURL(_ url: URL, hosts: [String]) -> Bool {
    guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
      url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
    return hosts.contains { allowed in
      let name = allowed.lowercased()
      return host == name || host.hasSuffix(".\(name)")
    }
  }

  private static func validatePage(_ page: FetchedPage) throws {
    if page.statusCode == 403 || page.statusCode == 429 || isChallengePage(page.document) {
      throw SourceCheckError.challenge("The site showed a bot challenge or returned HTTP \(page.statusCode)")
    }
    guard (200..<300).contains(page.statusCode) else { throw SourceCheckError.fetchFailed("HTTP \(page.statusCode)") }
    if page.effectiveURL.path.localizedCaseInsensitiveContains("login") {
      throw SourceCheckError.challenge("redirected to a login page")
    }
  }
}
