import Dependencies
import Foundation
import MapKit

public struct Coordinate: Sendable, Hashable {
  public var latitude: Double
  public var longitude: Double

  public init(latitude: Double, longitude: Double) {
    self.latitude = latitude
    self.longitude = longitude
  }
}

public enum TravelMode: Sendable, Hashable {
  case walking, transit
}

public struct TravelTimeClient: Sendable {
  public var minutes: @Sendable (Coordinate, Coordinate, TravelMode, Date?) async -> Int?

  public init(minutes: @escaping @Sendable (Coordinate, Coordinate, TravelMode, Date?) async -> Int?) {
    self.minutes = minutes
  }

  public static let liveValue = Self { from, to, mode, departure in
    let request = MKDirections.Request()
    request.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
    request.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
    request.transportType = mode == .walking ? .walking : .transit
    request.departureDate = departure
    guard let response = try? await MKDirections(request: request).calculateETA() else { return nil }
    return Int(ceil(response.expectedTravelTime / 60))
  }
}

private enum TravelTimeClientKey: DependencyKey {
  static let liveValue = TravelTimeClient.liveValue
  static let testValue = TravelTimeClient(minutes: unimplemented("TravelTimeClient.minutes", placeholder: nil))
  static let previewValue = TravelTimeClient { _, _, mode, _ in mode == .walking ? 14 : 22 }
}

extension DependencyValues {
  public var travelTimeClient: TravelTimeClient {
    get { self[TravelTimeClientKey.self] }
    set { self[TravelTimeClientKey.self] = newValue }
  }
}

public actor TravelTimes {
  private struct Key: Hashable {
    var fromLatitude: Int
    var fromLongitude: Int
    var toLatitude: Int
    var toLongitude: Int
    var mode: TravelMode
    var hour: Int?

    init(from: Coordinate, to: Coordinate, mode: TravelMode, departure: Date?) {
      fromLatitude = Int((from.latitude * 10_000).rounded())
      fromLongitude = Int((from.longitude * 10_000).rounded())
      toLatitude = Int((to.latitude * 10_000).rounded())
      toLongitude = Int((to.longitude * 10_000).rounded())
      self.mode = mode
      hour = departure.map { Int(floor($0.timeIntervalSince1970 / 3600)) }
    }
  }

  private let client: TravelTimeClient
  private var answers: [Key: Int] = [:]
  private struct Pending {
    var id: UUID
    var task: Task<Int?, Never>
    var waiters: Set<UUID>
  }
  private var pending: [Key: Pending] = [:]
  private var lastRequest: Task<Int?, Never>?

  public init(client: TravelTimeClient) { self.client = client }

  public func minutes(from: Coordinate, to: Coordinate, mode: TravelMode, departingAt: Date?) async -> Int? {
    let key = Key(from: from, to: to, mode: mode, departure: departingAt)
    if let answer = answers[key] { return answer }
    let waiter = UUID()
    let entry: Pending
    if var existing = pending[key] {
      existing.waiters.insert(waiter)
      pending[key] = existing
      entry = existing
    } else {
      let previous = lastRequest
      let task = Task<Int?, Never> {
        _ = await previous?.value
        guard !Task.isCancelled else { return nil }
        return await client.minutes(from, to, mode, departingAt)
      }
      lastRequest = task
      entry = Pending(id: UUID(), task: task, waiters: [waiter])
      pending[key] = entry
    }
    let answer = await withTaskCancellationHandler {
      await entry.task.value
    } onCancel: {
      Task { await self.cancelWaiter(waiter, key: key, requestID: entry.id) }
    }
    if pending[key]?.id == entry.id {
      pending[key] = nil
      if let answer { answers[key] = answer }
    }
    return answer
  }

  private func cancelWaiter(_ waiter: UUID, key: Key, requestID: UUID) {
    guard var entry = pending[key], entry.id == requestID else { return }
    entry.waiters.remove(waiter)
    if entry.waiters.isEmpty {
      entry.task.cancel()
      pending[key] = nil
    } else {
      pending[key] = entry
    }
  }
}
