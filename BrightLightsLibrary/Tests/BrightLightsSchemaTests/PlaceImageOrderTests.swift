import BrightLightsSchema
import Foundation
import Testing

struct PlaceImageOrderTests {
  private struct Image: PlaceImageOrderable, Equatable {
    var id: UUID
    var position: Int
    var createdAt = Date(timeIntervalSince1970: 0)
  }

  private let a = Image(id: UUID(0), position: 0)
  private let b = Image(id: UUID(1), position: 1)
  private let c = Image(id: UUID(2), position: 2)

  @Test func withoutALocalOrderTheFetchedOrderShows() {
    #expect(PlaceImageOrder.displayed([c, a, b], localOrder: nil) == [a, b, c])
  }

  @Test func aLocalOrderShowsAheadOfTheFetch() {
    #expect(PlaceImageOrder.displayed([a, b, c], localOrder: [c.id, a.id, b.id]) == [c, a, b])
  }

  @Test func aRemovedPictureDropsOutOfTheLocalOrder() {
    #expect(PlaceImageOrder.displayed([a, c], localOrder: [c.id, b.id, a.id]) == [c, a])
  }

  @Test func aPictureTheLocalOrderDoesNotNameStillShows() {
    let added = Image(id: UUID(3), position: 3)
    #expect(PlaceImageOrder.displayed([a, b, c, added], localOrder: [b.id, a.id, c.id]) == [b, a, c, added])
  }
}

private extension UUID {
  init(_ value: Int) {
    self.init(uuidString: String(format: "00000000-0000-4000-8000-%012d", value))!
  }
}
