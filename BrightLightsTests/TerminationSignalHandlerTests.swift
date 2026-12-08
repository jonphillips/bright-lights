import Dependencies
import Testing

@testable import BrightLights

struct TerminationSignalHandlerTests {
  @Test("SIGTERM handling is installed in the live app context only")
  func liveContextInstallsHandlerAndNonLiveContextsSkipIt() {
    #expect(shouldInstallTerminationSignalHandler(context: .live))
    #expect(!shouldInstallTerminationSignalHandler(context: .test))
    #expect(!shouldInstallTerminationSignalHandler(context: .preview))
  }
}
