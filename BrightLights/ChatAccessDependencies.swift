import ChatAccessKit
import Dependencies

private enum BrightLightsChatAccessContainerKey: DependencyKey {
  static var liveValue: ChatAccessContainerClient {
#if DEBUG
    .live(containerIdentifier: "iCloud.com.jonphillips.BrightLights", isDevelopment: true, appName: "Bright Lights")
#else
    .live(containerIdentifier: "iCloud.com.jonphillips.BrightLights", isDevelopment: false, appName: "Bright Lights")
#endif
  }
}

extension DependencyValues {
  var brightLightsChatAccessContainer: ChatAccessContainerClient {
    get { self[BrightLightsChatAccessContainerKey.self] }
    set { self[BrightLightsChatAccessContainerKey.self] = newValue }
  }
}
