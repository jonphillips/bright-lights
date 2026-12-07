import Testing
@testable import BrightLights

@Suite struct ShareSyncPolicyTests {
  @Test func foregroundRestartIsNeededOnlyWhenPendingRowsExist() {
    #expect(!BrightLightsSyncPolicy.shouldRestartForPendingChanges(0))
    #expect(!BrightLightsSyncPolicy.shouldRestartForPendingChanges(-1))
    #expect(BrightLightsSyncPolicy.shouldRestartForPendingChanges(1))
  }
}
