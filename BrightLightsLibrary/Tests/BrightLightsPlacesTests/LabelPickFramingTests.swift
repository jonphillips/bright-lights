import Foundation
import Testing

@testable import BrightLightsPlaces

@Suite struct LabelPickFramingTests {
  let greenpoint: Set<UUID> = [UUID()]
  let williamsburg: Set<UUID> = [UUID()]

  /// `#expect` can't mutate, so the load happens outside it.
  private func frame(_ framing: inout LabelPickFraming, _ pick: Set<UUID>) -> Bool { framing.loaded(for: pick) }

  @Test func theFirstLoadFramesAndALaterLoadOfTheSamePickDoesNot() {
    var framing = LabelPickFraming()
    #expect(frame(&framing, greenpoint))
    #expect(!frame(&framing, greenpoint))
    #expect(!frame(&framing, greenpoint))
  }

  @Test func offAndOnAgainFramesOnce() {
    var framing = LabelPickFraming()
    #expect(frame(&framing, greenpoint))
    framing.reset()
    #expect(frame(&framing, greenpoint))
    #expect(!frame(&framing, greenpoint))
  }

  @Test func anEmptyFirstLoadCountsSoALaterOneDoesNotFrame() {
    var framing = LabelPickFraming()
    #expect(frame(&framing, greenpoint))  // the pick had no places
    #expect(!frame(&framing, greenpoint))  // the first place labelled with it
  }

  @Test func switchingAToBToAFramesEachTime() {
    var framing = LabelPickFraming()
    #expect(frame(&framing, greenpoint))
    #expect(frame(&framing, williamsburg))
    #expect(frame(&framing, greenpoint))
  }

  @Test func noPickNeverFrames() {
    var framing = LabelPickFraming()
    #expect(!frame(&framing, []))
  }
}
