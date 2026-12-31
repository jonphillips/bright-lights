import BrightLightsSchema
import BrightLightsTaste
import Foundation
import Testing

@Suite struct ArtistPlaysTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func decodesVersionOneAndRejectsInvalidOrNewerFiles() throws {
    let json = """
      {"version":1,"generatedAt":"2026-12-18T09:00:00Z","artists":[
        {"names":["Example Band","The Example Band"],"plays":214,"selectionsYears":[2024],"replayYears":[2023,2025]}
      ]}
      """
    let file = try ArtistPlaysFile.decode(Data(json.utf8))
    #expect(file.version == 1)
    #expect(file.artists[0].plays == 214)
    #expect(try ArtistPlaysFile.decode(JSONEncoder().encode(file)) == file)
    let punctuation = ArtistPlaysFile(generatedAt: now, artists: [artist(["!!!"], plays: 10)])
    #expect(try ArtistPlaysFile.decode(JSONEncoder().encode(punctuation)) == punctuation)
    #expect(throws: ArtistPlaysFileError.newerVersion(2)) {
      try ArtistPlaysFile.decode(Data(#"{"version":2}"#.utf8))
    }
    for invalid in [
      #"{"version":1,"generatedAt":"2026-12-18T09:00:00Z"}"#,
      #"{"version":1,"generatedAt":"2026-12-18T09:00:00Z","artists":[{"names":[],"plays":5,"selectionsYears":[],"replayYears":[]}]}"#,
      #"{"version":1,"generatedAt":"2026-12-18T09:00:00Z","artists":[{"names":[" "],"plays":5,"selectionsYears":[],"replayYears":[]}]}"#,
      #"{"version":1,"generatedAt":"yesterday","artists":[]}"#,
      "not JSON"
    ] {
      #expect(throws: ArtistPlaysFileError.invalid) { try ArtistPlaysFile.decode(Data(invalid.utf8)) }
    }
  }

  @Test func matchesNamesAliasesAndTitlePartsWithTheOneWordThreshold() {
    let file = ArtistPlaysFile(generatedAt: now, artists: [
      artist(["The Harbor Lights", "Harbor Glow"], plays: 40, selections: [2022, 2024], replay: [2025]),
      artist(["Simon & Garfunkel"], plays: 30),
      artist(["Low"], plays: 24),
      artist(["High"], plays: 25),
      artist(["Year"], plays: 1, replay: [2023]),
      artist(["Other"], plays: 2),
      artist(["Old Act"], plays: 90)
    ])
    let listings = [
      listing("Ignored", performers: #"["Harbor Glow","harbor lights"]"#),
      listing("Simon & Garfunkel with High"),
      listing("Low / Year + Other"),
      listing("Anything", performers: #"["Low"]"#),
      listing("Old Act", starts: now.addingTimeInterval(-2 * 86_400)),
      listing("Old Act", starts: now.addingTimeInterval(-2 * 86_400), closes: now)
    ]
    let matches = ArtistPlaysMatch.matches(file: file, listings: listings, now: now, calendar: .current)
    #expect(matches.map(\.key) == ["harbor glow", "harbor lights", "high", "low", "old act", "simon garfunkel", "year"])
    #expect(matches.first?.name == "The Harbor Lights")
    #expect(matches.first?.selectionsYear == 2024)
    #expect(matches.first?.replayYear == 2025)
    #expect(ArtistPlaysMatch.key("  THE Hárbor—Lights ") == "harbor lights")
    #expect(ArtistPlaysMatch.matches(listing("Low"), artistKeys: ["low"], titleArtistKeys: []) == false)
    #expect(ArtistPlaysMatch.matches(listing("Low", performers: #"["Low"]"#),
      artistKeys: ["low"], titleArtistKeys: []) == true)
  }

  @Test func resolvesSharedKeysByPlayCountAndUsesNewYorkDay() {
    let date = ISO8601DateFormatter()
    let late = date.date(from: "2026-12-19T03:00:00Z")!
    let today = date.date(from: "2026-12-18T05:00:00Z")!
    let yesterday = today.addingTimeInterval(-1)
    let file = ArtistPlaysFile(generatedAt: late, artists: [
      artist(["Small Name", "Shared Name"], plays: 6),
      artist(["Large Name", "Shared Name"], plays: 50)
    ])
    let matches = ArtistPlaysMatch.matches(file: file, listings: [
      listing("Shared Name", starts: today), listing("Small Name", starts: yesterday)
    ], now: late, calendar: Calendar(identifier: .gregorian))
    #expect(matches.map(\.key) == ["shared name"])
    #expect(matches.first?.name == "Large Name")
  }

  @Test func displaysMostPlayedAndPrefersSelections() {
    let household = UUID()
    let plays = [
      play("one", name: "One", plays: 10, replay: 2025, household: household),
      play("two", name: "Two", plays: 214, selections: 2024, replay: 2025, household: household)
    ]
    #expect(ArtistPlaysLookup(plays: plays, householdID: household).line(for: listing("Show", performers: #"["One","Two"]"#))
      == "Jon played 214× · Two · Selections 2024")
    #expect(ArtistPlaysLookup(plays: plays, householdID: household).line(for: listing("One", performers: #"["One"]"#))
      == "Jon played 10× · One · Replay 2025")
    #expect(ArtistPlaysLookup(plays: [play("one", name: "One", plays: 10, household: household)], householdID: household).line(for: listing("One")) == nil)
    #expect(ArtistPlaysLookup(plays: [play("two", name: "Two", plays: 25, household: household)], householdID: household).line(for: listing("Two"))
      == "Jon played 25× · Two")
  }

  @Test func lookupUsesOnlyTheHouseholdAndBreaksTiesByKey() {
    let household = UUID()
    let plays = [
      play("beta", name: "Beta", plays: 30, household: household),
      play("alpha", name: "Alpha", plays: 30, household: household),
      play("other", name: "Other", plays: 100, household: UUID()),
      play("low", name: "Low", plays: 24, household: household)
    ]
    let lookup = ArtistPlaysLookup(plays: plays, householdID: household)
    #expect(lookup.artistKeys == ["alpha", "beta", "low"])
    #expect(lookup.line(for: listing("Other")) == nil)
    #expect(lookup.line(for: listing("Low")) == nil)
    #expect(lookup.line(for: listing("Show", performers: #"["Beta","Alpha"]"#)) == "Jon played 30× · Alpha")
  }

  @Test func likelyFirstRespectsVerdictsAndNegativeShowOrPerformerEvidence() {
    let matched = listing("Matched Show", performers: #"["Good Artist"]"#)
    let plain = listing("Plain Show", starts: now.addingTimeInterval(-100))
    let negative = listing("Rejected Show", performers: #"["Bad Artist"]"#)
    let performerNegative = listing("Another Show", performers: #"["Bad Artist"]"#)
    let records = (0..<3).map { index in
      TasteRecord(id: UUID(), householdID: UUID(), sourceRegistryID: "venue", sourceName: "Venue",
        stableKey: "record-\(index)", title: "Rejected Show", performers: #"["Bad Artist"]"#, room: nil,
        startsAt: now, kind: .cleared, firstDecidedAt: now, updatedAt: now)
    }
    let counts = TasteCounts(records: records)
    let keys: Set<String> = ["good artist", "bad artist"]
    let sorted = counts.sorted([plain, negative, performerNegative, matched], sourceRegistryID: "venue", artistKeys: keys)
    #expect(sorted.first?.id == matched.id)
    #expect(sorted.last?.id == negative.id || sorted.last?.id == performerNegative.id)
    #expect(counts.sorted([plain, matched], sourceRegistryID: "venue", verdicts: [plain.id: .keep, matched.id: .clear],
      artistKeys: keys).first?.id == plain.id)
    #expect(counts.sorted([plain, matched], sourceRegistryID: "venue", likelyFirst: false, artistKeys: keys).first?.id == plain.id)
  }

  private func artist(_ names: [String], plays: Int, selections: [Int] = [], replay: [Int] = []) -> ArtistPlaysFile.Artist {
    .init(names: names, plays: plays, selectionsYears: selections, replayYears: replay)
  }

  private func listing(_ title: String, performers: String = "[]", starts: Date? = nil, closes: Date? = nil) -> Listing {
    Listing(id: UUID(), sourceID: UUID(), stableKey: UUID().uuidString, title: title, performers: performers,
      startsAt: starts ?? now, closesAt: closes, rung: .adapter, capturedBy: .mac)
  }

  private func play(_ key: String, name: String, plays: Int, selections: Int? = nil, replay: Int? = nil,
    household: UUID) -> ArtistPlay {
    ArtistPlay(id: UUID(), householdID: household, artistKey: key, name: name, plays: plays,
      selectionsYear: selections, replayYear: replay, updatedAt: now)
  }
}
