import BrightLightsChecking
import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import OSLog
import SQLiteData
import Sharing
#if os(macOS)
import AppKit
import ServiceManagement

@MainActor
final class BrightLightsMacDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#endif

@MainActor
@Observable
final class CheckerRuntime {
  enum State: Equatable {
    case idle
    case checking(startedAt: Date, trigger: CheckReportTrigger)
  }

  struct Pass {
    var trigger: CheckReportTrigger
    var startedAt: Date
    var duration: TimeInterval
    var reports: [SourceCheckReport]
    var artists: ArtistPlaysStatus?
  }

  struct PassOutput {
    var reports: [SourceCheckReport]
    var artists: ArtistPlaysStatus? = nil
  }

  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  private(set) var state: State = .idle
  private(set) var lastPass: Pass?

  #if os(macOS)
  private static let scheduleInterval: TimeInterval = 60 * 60 // M1 S3 specifies an hourly scheduler tick.
  private static let scheduleTolerance = scheduleInterval / 4 // A quarter-tick grace is 15 minutes.
  @ObservationIgnored private var scheduler: NSBackgroundActivityScheduler?

  func startIfEnabled() {
    @Shared(.checkerEnabled) var checkerEnabled
    guard checkerEnabled else { return }
    guard scheduler == nil else { return }
    let activity = NSBackgroundActivityScheduler(identifier: "com.jonphillips.BrightLights.check-sources")
    activity.interval = Self.scheduleInterval
    activity.tolerance = Self.scheduleTolerance
    activity.repeats = true
    activity.schedule { [weak self] completion in
      Task { @MainActor in
        await self?.check(all: false, trigger: .scheduled)
        completion(.finished)
      }
    }
    scheduler = activity
  }

  func restoreLoginItemIfNeeded() async {
    @Shared(.checkerEnabled) var checkerEnabled
    @Shared(.checkerDeviceID) var deviceID
    @Shared(.checkerRegistrationError) var checkerRegistrationError
    guard checkerEnabled, BrightLightsSyncPolicy.isEnabled(
      debugOptIn: UserDefaults.standard.bool(forKey: "BrightLightsCloudKitSyncEnabled")
    ),
      let id = UUID(uuidString: deviceID), SMAppService.mainApp.status != .enabled
    else { return }
    @Dependency(\.defaultDatabase) var db
    let holdsLease = (try? await db.read {
      let sharing = try Household.sharingLookup(in: $0)
      return try CheckerLease.holds(deviceID: id, sharing: sharing, in: $0)
    }) == true
    guard holdsLease else { return }
    do {
      try SMAppService.mainApp.register()
      $checkerRegistrationError.withLock { $0 = "" }
    } catch {
      let message = error.localizedDescription
      $checkerRegistrationError.withLock { $0 = message }
      Logger(subsystem: "com.jonphillips.BrightLights", category: "SourceChecks")
        .error("Could not restore login item registration: \(message)")
    }
  }

  func stop() {
    scheduler?.invalidate()
    scheduler = nil
  }

  func checkNow(all: Bool) async {
    await check(all: all, trigger: .manual)
  }
  #endif

  @discardableResult
  func runPass(trigger: CheckReportTrigger, operation: () async -> PassOutput?) async -> Bool {
    guard state == .idle else { return false }
    let startedAt = dateNow
    state = .checking(startedAt: startedAt, trigger: trigger)
    defer { state = .idle }
    guard let output = await operation() else { return false }
    lastPass = Pass(trigger: trigger, startedAt: startedAt, duration: dateNow.timeIntervalSince(startedAt),
      reports: output.reports, artists: output.artists)
    return true
  }

  #if os(macOS)
  private func check(all: Bool, trigger: CheckReportTrigger) async {
    await runPass(trigger: trigger) { await performCheck(all: all, trigger: trigger) }
  }

  private func performCheck(all: Bool, trigger: CheckReportTrigger) async -> PassOutput? {
    let syncEnabled = BrightLightsSyncPolicy.isEnabled(
      debugOptIn: UserDefaults.standard.bool(forKey: "BrightLightsCloudKitSyncEnabled")
    )
    @Shared(.checkerEnabled) var checkerEnabled
    let checkerIsEnabled = checkerEnabled
    guard syncEnabled, checkerIsEnabled else { return nil }
    @Shared(.checkerDeviceID) var deviceID
    guard let id = UUID(uuidString: deviceID) else { return nil }
    @Dependency(\.defaultDatabase) var db
    @Dependency(\.defaultSyncEngine) var syncEngine
    @Dependency(\.checkReportClient) var checkReportClient
    let mayCheck = (try? await db.read {
      let sharing = try Household.sharingLookup(in: $0)
      return try CheckerLease.mayCheck(
        deviceID: id, checkerEnabled: checkerIsEnabled, syncEnabled: syncEnabled,
        sharing: sharing, in: $0
      )
    }) == true
    guard mayCheck else { return nil }
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Checking Bright Lights sources")
    defer { ProcessInfo.processInfo.endActivity(activity) }
    do {
      try await syncEngine.syncChanges()
    } catch {
      Logger(subsystem: "com.jonphillips.BrightLights", category: "SourceChecks")
        .error("CloudKit sync before source check failed: \(error.localizedDescription, privacy: .public)")
    }
    let checker = SourceChecker()
    let checkedAt = dateNow
    let passReport = await checker.runPassWithHours(in: db, checkAll: all, now: checkedAt)
    let artists = await ArtistPlaysChecker.run(in: db, now: checkedAt)
    do {
      try await syncEngine.syncChanges()
    } catch {
      Logger(subsystem: "com.jonphillips.BrightLights", category: "SourceChecks")
        .error("CloudKit sync after source check failed: \(error.localizedDescription, privacy: .public)")
    }
    let output = PassOutput(reports: passReport.sources, artists: artists)
    // Most hourly ticks check nothing; they write no report lines. The artist status rides with a pass that did.
    guard !passReport.sources.isEmpty || passReport.hours.tried > 0 else { return output }
    do {
      let sources = try await db.read { try Source.canonical.fetchAll($0) }
      let sourcesByID = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
      let deviceName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
      let build = BuildStamp.fromMainBundle().displayValue
      let records = passReport.sources.compactMap { report in
        sourcesByID[report.sourceID].map {
          CheckReportRecord(checkedAt: checkedAt, trigger: trigger, build: build,
            deviceName: deviceName, source: $0, report: report)
        }
      }
      let hoursRecord = passReport.hours.tried > 0
        ? HoursCheckReportRecord(checkedAt: checkedAt, build: build, report: passReport.hours) : nil
      let artistsRecord = artists.map { ArtistPlaysCheckReportRecord(checkedAt: checkedAt, build: build, status: $0) }
      try await checkReportClient.append(records, hoursRecord, artistsRecord, checkedAt, id)
    } catch {
      Logger(subsystem: "com.jonphillips.BrightLights", category: "SourceChecks")
        .error("Could not append check report: \(error.localizedDescription, privacy: .public)")
    }
    return output
  }
  #endif
}
