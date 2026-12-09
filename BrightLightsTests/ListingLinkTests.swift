import Testing
@testable import BrightLights

struct ListingLinkTests {
  @Test func eventPageComesBeforeDistinctTickets() {
    #expect(ListingDisplay.links(
      eventURL: "https://events.example/show", ticketURL: "https://tickets.example/show",
      listingURL: "https://venue.example/calendar"
    ) == [
      ListingDisplay.Link(kind: .eventPage, url: "https://events.example/show"),
      ListingDisplay.Link(kind: .tickets, url: "https://tickets.example/show")
    ])
  }

  @Test func identicalEventAndTicketURLsShowOnce() {
    #expect(ListingDisplay.links(
      eventURL: "https://events.example/show", ticketURL: "https://events.example/show",
      listingURL: "https://venue.example/calendar"
    ) == [ListingDisplay.Link(kind: .eventPage, url: "https://events.example/show")])
  }

  @Test func ticketsOrVenueCalendarFillTheMissingEventPage() {
    #expect(ListingDisplay.links(
      eventURL: nil, ticketURL: "https://tickets.example/show", listingURL: "https://venue.example/calendar"
    ) == [ListingDisplay.Link(kind: .tickets, url: "https://tickets.example/show")])
    #expect(ListingDisplay.links(
      eventURL: nil, ticketURL: nil, listingURL: "https://venue.example/calendar"
    ) == [ListingDisplay.Link(kind: .venueCalendar, url: "https://venue.example/calendar")])
  }
}
