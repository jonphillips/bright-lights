#if os(iOS)
import BrightLightsPlaces
import Dependencies
import Foundation
import Observation

/// The device-location layer of one map, as a single value (ADR-0021).
/// There is no "has a dot but also an error" state and no separate `isAuthorized`
/// flag to keep in step.
enum DeviceLocationState: Equatable, Sendable {
  /// Authorization hasn't been asked for. The map offers its own button, and
  /// tapping it is what asks (ADR-0021 §1, §3).
  case offered
  /// The system prompt is up. The button stays put but is inert.
  case asking
  /// Authorized: the map draws the blue dot and the system location button.
  case tracking
  /// Denied, restricted, or Location Services off system-wide. No dot, no button,
  /// no complaint (ADR-0021 §1).
  case withheld
}

struct DeviceCoordinate: Equatable, Sendable {
  let latitude: Double
  let longitude: Double
}

/// View-scoped owner of a map's device-location state. Held in a map view's
/// `@State`, it lives exactly as long as that view does — which is the whole
/// persistence story for location in this app (ADR-0021 §1): nothing here is
/// written to SQLite or handed to the sync engine.
///
/// It exists as a model rather than raw view state so the branch that decides
/// whether to prompt is testable, and so the client arrives by `@Dependency`
/// rather than being reached for from a view.
@MainActor
@Observable
final class DeviceLocationModel {
  private(set) var state: DeviceLocationState
  private(set) var coordinate: DeviceCoordinate?
  private(set) var nearRadius: NearRadius?

  var isFollowing: Bool { state == .tracking && nearRadius != nil }

  @ObservationIgnored @Dependency(\.locationClient) private var locationClient

  init() {
    @Dependency(\.locationClient) var locationClient
    self.state = Self.state(for: locationClient.authorization())
  }

  /// Re-read authorization without prompting — the user may have changed it in
  /// Settings while the app was away. Leaves a live prompt alone.
  func refresh() {
    guard state != .asking else { return }
    updateState(Self.state(for: locationClient.authorization()))
  }

  func setNearRadius(_ radius: NearRadius?) {
    guard radius == nil || state == .tracking else { return }
    nearRadius = radius
    if radius == nil { coordinate = nil }
  }

  func nearMeTapped() async {
    await locationButtonTapped()
    if state == .tracking { setNearRadius(.halfMile) }
  }

  /// The user tapped "show my location". Starting the stream is what raises the
  /// system prompt; we consume it only until the question is settled, then take
  /// the authorization value itself as the answer rather than trusting a reading
  /// that may have been emitted mid-prompt.
  ///
  /// Nothing keeps streaming afterwards: once authorized, MapKit's own
  /// `UserAnnotation` maintains the dot. Places' Near me, which needs the coordinate,
  /// follows it with `followCoordinate()`.
  func locationButtonTapped() async {
    guard state == .offered else { return }
    state = .asking
    for await reading in locationClient.updates() {
      if reading == .awaitingAuthorization { continue }
      break
    }
    updateState(Self.state(for: locationClient.authorization()))
  }

  /// Consume ephemeral coordinates for a surface that needs to frame the device
  /// explicitly. Places owns this task and runs it only while `isFollowing`: authorized
  /// and Near me on. Turning Near me off, or losing authorization, clears the last fix.
  func followCoordinate() async {
    guard isFollowing else { return }
    defer { coordinate = nil }
    for await reading in locationClient.updates() {
      guard !Task.isCancelled, isFollowing else { return }
      switch reading {
      case let .located(latitude, longitude):
        coordinate = DeviceCoordinate(latitude: latitude, longitude: longitude)
      case .denied, .restricted:
        updateState(.withheld)
        return
      case .awaitingAuthorization, .unavailable:
        break
      }
    }
  }

  private func updateState(_ newState: DeviceLocationState) {
    state = newState
    if newState != .tracking {
      setNearRadius(nil)
    }
  }

  private static func state(for authorization: LocationAuthorization) -> DeviceLocationState {
    switch authorization {
    case .notDetermined: .offered
    case .authorized: .tracking
    case .denied, .restricted: .withheld
    }
  }
}

#endif
