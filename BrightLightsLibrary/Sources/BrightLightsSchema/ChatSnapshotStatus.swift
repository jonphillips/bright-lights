import Foundation
import Sharing

extension SharedKey where Self == AppStorageKey<Date?>.Default {
  public static var chatSnapshotLastWritten: Self {
    Self[.appStorage("BrightLightsChatSnapshotLastWritten"), default: nil]
  }
}

extension SharedKey where Self == AppStorageKey<String?>.Default {
  public static var chatSnapshotFailure: Self {
    Self[.appStorage("BrightLightsChatSnapshotLastFailure"), default: nil]
  }
}

extension SharedKey where Self == AppStorageKey<Date?>.Default {
  public static var chatSnapshotFailureDate: Self {
    Self[.appStorage("BrightLightsChatSnapshotLastFailureDate"), default: nil]
  }
}
