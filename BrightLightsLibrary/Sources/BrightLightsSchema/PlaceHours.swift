import Foundation
import OpeningHoursKit

public enum PlaceHoursSource: String, Codable, Sendable {
  case website
  case hand
}

/// A weekly schedule and its provenance as one value. Hand edits cannot retain a URL or quote.
public struct PlaceHours: Equatable, Codable, Sendable {
  public var hours: WeeklyHours
  public var source: PlaceHoursSource
  public var sourceURL: String?
  public var asPrinted: String?
  public var readAt: Date

  public init(hours: WeeklyHours, source: PlaceHoursSource, sourceURL: String? = nil,
    asPrinted: String? = nil, readAt: Date) {
    self.hours = hours
    self.source = source
    self.sourceURL = source == .website ? sourceURL : nil
    self.asPrinted = source == .website ? asPrinted : nil
    self.readAt = readAt
  }
}

