import BrightLightsChecking
import BrightLightsSchema
import BrightLightsTaste
import Dependencies
import Foundation
import OSLog
import SQLiteData

struct ArtistPlaysFileClient: Sendable {
  var read: @Sendable () async -> Result<Data, ArtistPlaysFileError>
}

extension ArtistPlaysFileClient: DependencyKey {
  static var liveValue: Self {
    #if os(macOS)
    Self {
      await Task.detached(priority: .utility) {
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: "iCloud.com.jonphillips.platform")
        else { return .failure(ArtistPlaysFileError.missing) }
        let file = container.appendingPathComponent("Documents/Vinyl Fever/Exports/artist-plays.json")
        var coordinationError: NSError?
        var result: Result<Data, ArtistPlaysFileError> = .failure(.unreadable)
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: file, options: [], error: &coordinationError) {
          url in
          do { result = .success(try Data(contentsOf: url)) }
          catch { result = .failure(Self.readError(error)) }
        }
        if let coordinationError { return .failure(Self.readError(coordinationError)) }
        return result
      }.value
    }
    #else
    Self { .failure(.missing) }
    #endif
  }

  static var testValue: Self { Self { .failure(.missing) } }

  private static func readError(_ error: any Error) -> ArtistPlaysFileError {
    let error = error as NSError
    if (error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileReadNoSuchFile.rawValue)
      || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)) {
      return .missing
    }
    return .unreadable
  }
}

extension DependencyValues {
  var artistPlaysFileClient: ArtistPlaysFileClient {
    get { self[ArtistPlaysFileClient.self] }
    set { self[ArtistPlaysFileClient.self] = newValue }
  }
}

enum ArtistPlaysChecker {
  static func run(in database: any DatabaseWriter, now: Date) async -> ArtistPlaysStatus? {
    @Dependency(\.artistPlaysFileClient) var client
    @Dependency(\.uuid) var uuid
    let file: ArtistPlaysFile
    do {
      let data = try await client.read().get()
      file = try ArtistPlaysFile.decode(data)
    } catch {
      switch error {
      case .missing: return .missing
      case .newerVersion: return .newerVersion
      case .invalid, .unreadable: return .invalid
      }
    }
    do {
      let count = try await database.write { db in
        let sharing = try Household.sharingLookup(in: db)
        guard let household = try Household.canonical(in: db, sharing: sharing) else { return 0 }
        let sources = try Source.where { $0.householdID.eq(household.id) }.fetchAll(db)
        let sourceIDs = Set(sources.map(\.id))
        let listings = try Listing.canonical.fetchAll(db).filter { sourceIDs.contains($0.sourceID) }
        let matches = ArtistPlaysMatch.matches(file: file, listings: listings, now: now, calendar: .current)
        _ = try ArtistPlayOperations.apply(matches, householdID: household.id, now: now, makeID: { uuid() }, in: db)
        return Set(matches.map(\.name)).count
      }
      return .matched(count: count, generatedAt: file.generatedAt)
    } catch {
      Logger(subsystem: "com.jonphillips.BrightLights", category: "SourceChecks")
        .error("Could not store artist plays: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }
}
