import Dependencies
import Testing
@testable import BrightLights

@MainActor
struct CheckerRuntimeTests {
  @Test func tracksScheduledAndManualPassesAndRejectsOverlap() async {
    await withDependencies {
      $0.date.now = .distantPast
    } operation: {
      let checker = CheckerRuntime()
      let (started, signalStarted) = AsyncStream<Void>.makeStream()
      let (finish, signalFinish) = AsyncStream<Void>.makeStream()
      let pass = Task {
        await checker.runPass(trigger: .scheduled) {
          signalStarted.yield(())
          for await _ in finish { break }
          return .init(reports: [])
        }
      }
      for await _ in started { break }
      #expect(checker.state == .checking(startedAt: .distantPast, trigger: .scheduled))
      let accepted = await checker.runPass(trigger: .manual) {
        Issue.record("An overlapping pass should not start")
        return .init(reports: [])
      }
      #expect(!accepted)
      signalFinish.yield(())
      #expect(await pass.value)
      #expect(checker.state == .idle)
      #expect(checker.lastPass?.trigger == .scheduled)
      #expect(checker.lastPass?.startedAt == .distantPast)
      #expect(checker.lastPass?.duration == .zero)
      #expect(await checker.runPass(trigger: .manual) { .init(reports: []) })
      #expect(checker.lastPass?.trigger == .manual)
      #expect(!(await checker.runPass(trigger: .scheduled) { nil }))
      #expect(checker.lastPass?.trigger == .manual)
    }
  }
}
