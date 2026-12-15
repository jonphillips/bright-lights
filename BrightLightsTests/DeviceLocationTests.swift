#if os(iOS)
import BrightLightsPlaces
import CoreLocation
import Dependencies
import Foundation
import Testing
import Synchronization

@testable import BrightLights

private final class Box<Value: Sendable>: Sendable {
  private let storage: Mutex<Value>
  init(_ value: Value) { storage = Mutex(value) }
  var value: Value {
    get { storage.withLock { $0 } }
    set { storage.withLock { $0 = newValue } }
  }
}

/// The device-location layer (ADR-0021). What is worth pinning down here is the
/// *prompting* branch — that the app asks exactly once, only on a tap, and that a
/// refusal settles into the silent state — plus the classification of a raw
/// `CLLocationUpdate`, which is the one place a CoreLocation value becomes an
/// app value.
@MainActor
struct DeviceLocationModelTests {
  /// A client whose authorization answer can change between calls, so a test can
  /// model the user answering the system prompt.
  private static func client(
    authorization: @escaping @Sendable () -> LocationAuthorization,
    readings: [LocationReading] = []
  ) -> LocationClient {
    LocationClient(
      authorization: authorization,
      updates: {
        AsyncStream { continuation in
          for reading in readings { continuation.yield(reading) }
          continuation.finish()
        }
      })
  }

  @Test func offersTheButtonWhenAuthorizationHasNotBeenAsked() {
    let model = withDependencies {
      $0.locationClient = Self.client(authorization: { .notDetermined })
    } operation: {
      DeviceLocationModel()
    }
    #expect(model.state == .offered)
  }

  /// The dot appears without a tap when the user has already said yes — there is
  /// no prompt left to avoid.
  @Test func tracksImmediatelyWhenAlreadyAuthorized() {
    let model = withDependencies {
      $0.locationClient = Self.client(authorization: { .authorized })
    } operation: {
      DeviceLocationModel()
    }
    #expect(model.state == .tracking)
  }

  @Test(arguments: [LocationAuthorization.denied, .restricted])
  func showsNothingWhenLocationIsWithheld(_ authorization: LocationAuthorization) {
    let model = withDependencies {
      $0.locationClient = Self.client(authorization: { authorization })
    } operation: {
      DeviceLocationModel()
    }
    #expect(model.state == .withheld)
  }

  /// Opening a map must never start the stream — that is what raises the system
  /// prompt, and ADR-0021 §1 says only a tap may do that.
  @Test func initializingAndRefreshingNeverStartTheStream() {
    let started = Box(0)
    let client = LocationClient(
      authorization: { .notDetermined },
      updates: {
        started.value += 1
        return AsyncStream { $0.finish() }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    model.refresh()
    #expect(started.value == 0)
    #expect(model.state == .offered)
  }

  /// Tapping asks, the user grants, the map starts drawing the dot. The reading
  /// while the prompt is up is skipped, not treated as an answer.
  @Test func tappingTheButtonAsksAndThenTracksWhenGranted() async {
    let answered = Box(false)
    let client = LocationClient(
      authorization: { answered.value ? .authorized : .notDetermined },
      updates: {
        AsyncStream { continuation in
          continuation.yield(.awaitingAuthorization)
          answered.value = true
          continuation.yield(.located(latitude: 40.7144, longitude: -73.9614))
          continuation.finish()
        }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    #expect(model.state == .offered)
    await model.locationButtonTapped()
    #expect(model.state == .tracking)
  }

  @Test func tappingTheButtonAndBeingRefusedGoesQuiet() async {
    let answered = Box(false)
    let client = LocationClient(
      authorization: { answered.value ? .denied : .notDetermined },
      updates: {
        AsyncStream { continuation in
          continuation.yield(.awaitingAuthorization)
          answered.value = true
          continuation.yield(.denied)
          continuation.finish()
        }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    await model.locationButtonTapped()
    #expect(model.state == .withheld)
  }

  @Test func nearMeTappedWhileOfferedAsksAndTurnsOnHalfMile() async {
    let answered = Box(false)
    let client = LocationClient(
      authorization: { answered.value ? .authorized : .notDetermined },
      updates: {
        AsyncStream { continuation in
          answered.value = true
          continuation.yield(.located(latitude: 40.7144, longitude: -73.9614))
          continuation.finish()
        }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    await model.nearMeTapped()
    #expect(model.state == .tracking)
    #expect(model.nearRadius == .halfMile)
    #expect(model.isFollowing)
  }

  @Test func nearMeTappedAndRefusedStaysOff() async {
    let answered = Box(false)
    let client = LocationClient(
      authorization: { answered.value ? .denied : .notDetermined },
      updates: {
        AsyncStream { continuation in
          answered.value = true
          continuation.yield(.denied)
          continuation.finish()
        }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    await model.nearMeTapped()
    #expect(model.state == .withheld)
    #expect(model.nearRadius == nil)
    #expect(!model.isFollowing)
  }

  @Test func withholdingTurnsNearMeOffWhenSettingsChange() {
    let authorization = Box(LocationAuthorization.authorized)
    let client = Self.client(authorization: { authorization.value })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    model.setNearRadius(.halfMile)
    #expect(model.isFollowing)
    authorization.value = .denied
    model.refresh()
    #expect(model.state == .withheld)
    #expect(model.nearRadius == nil)
    #expect(!model.isFollowing)
  }

  /// Once the question is settled, the button is the system's and the app's own
  /// prompting path is closed — a stray call must not reopen a session.
  @Test func tappingOnceSettledDoesNotAskAgain() async {
    let started = Box(0)
    let client = LocationClient(
      authorization: { .authorized },
      updates: {
        started.value += 1
        return AsyncStream { $0.finish() }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    #expect(model.state == .tracking)
    await model.locationButtonTapped()
    #expect(started.value == 0)
    #expect(model.state == .tracking)
  }

  @Test func followCoordinateDoesNotStartUnlessTracking() async {
    let started = Box(0)
    let client = LocationClient(
      authorization: { .notDetermined },
      updates: {
        started.value += 1
        return AsyncStream { $0.finish() }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    await model.followCoordinate()
    #expect(started.value == 0)
  }

  @Test func followCoordinateRecordsFixesAndKeepsTheLastFixForOtherReadings() async {
    let continuation = Box<AsyncStream<LocationReading>.Continuation?>(nil)
    let client = LocationClient(
      authorization: { .authorized },
      updates: {
        AsyncStream { continuation.value = $0 }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    model.setNearRadius(.halfMile)
    let task = Task { await model.followCoordinate() }
    while continuation.value == nil { await Task.yield() }

    continuation.value?.yield(.located(latitude: 40.7144, longitude: -73.9614))
    let firstFix = DeviceCoordinate(latitude: 40.7144, longitude: -73.9614)
    while model.coordinate != firstFix { await Task.yield() }
    continuation.value?.yield(.unavailable)
    continuation.value?.yield(.awaitingAuthorization)
    continuation.value?.yield(.located(latitude: 40.7145, longitude: -73.9615))
    let latestFix = DeviceCoordinate(latitude: 40.7145, longitude: -73.9615)
    while model.coordinate != latestFix { await Task.yield() }
    #expect(model.coordinate == latestFix)
    task.cancel()
    await task.value
    #expect(model.coordinate == nil)
  }

  @Test func losingAuthorizationClearsTheLastFix() async {
    let continuation = Box<AsyncStream<LocationReading>.Continuation?>(nil)
    let client = LocationClient(
      authorization: { .authorized },
      updates: { AsyncStream { continuation.value = $0 } })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    model.setNearRadius(.halfMile)
    let task = Task { await model.followCoordinate() }
    while continuation.value == nil { await Task.yield() }
    continuation.value?.yield(.located(latitude: 40.7144, longitude: -73.9614))
    while model.coordinate == nil { await Task.yield() }
    continuation.value?.yield(.denied)
    await task.value
    #expect(model.state == .withheld)
    #expect(model.nearRadius == nil)
    #expect(!model.isFollowing)
    #expect(model.coordinate == nil)
  }

  @Test func authorizedWithoutNearMeDoesNotStartFollowing() async {
    let started = Box(0)
    let client = LocationClient(
      authorization: { .authorized },
      updates: {
        started.value += 1
        return AsyncStream { $0.finish() }
      })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    await model.followCoordinate()
    #expect(started.value == 0)
    #expect(!model.isFollowing)
  }

  /// A user who flips the switch in Settings while the app is away is picked up
  /// on the way back in, without a prompt.
  @Test func refreshPicksUpAuthorizationGrantedInSettings() {
    let granted = Box(false)
    let client = Self.client(authorization: { granted.value ? .authorized : .notDetermined })
    let model = withDependencies { $0.locationClient = client } operation: {
      DeviceLocationModel()
    }
    #expect(model.state == .offered)
    granted.value = true
    model.refresh()
    #expect(model.state == .tracking)
  }
}

/// Mapping CoreLocation's values onto the app's. Authorization is a plain
/// translation; a reading is a precedence rule, because one update can carry a
/// stale coordinate alongside the diagnostic that says it is the last one.
struct LocationClientMappingTests {
  @Test func authorizationMapsEveryStatus() {
    #expect(LocationAuthorization(.notDetermined) == .notDetermined)
    #expect(LocationAuthorization(.authorizedWhenInUse) == .authorized)
    #expect(LocationAuthorization(.authorizedAlways) == .authorized)
    #expect(LocationAuthorization(.denied) == .denied)
    #expect(LocationAuthorization(.restricted) == .restricted)
  }

  @Test func onlyNotDeterminedAndAuthorizedAreWorthOfferingAControlFor() {
    #expect(LocationAuthorization.notDetermined.canLocate)
    #expect(LocationAuthorization.authorized.canLocate)
    #expect(!LocationAuthorization.denied.canLocate)
    #expect(!LocationAuthorization.restricted.canLocate)
  }

  /// Refusal ends the stream; a missing fix does not.
  @Test func refusalIsTerminalAndAMissingFixIsNot() {
    #expect(LocationReading.denied.isTerminal)
    #expect(LocationReading.restricted.isTerminal)
    #expect(!LocationReading.unavailable.isTerminal)
    #expect(!LocationReading.awaitingAuthorization.isTerminal)
    #expect(!LocationReading.located(latitude: 0, longitude: 0).isTerminal)
  }
}

#endif
