# Effort — The trip tells the truth

Status: Ready
Summary: Eight bugs where a stay's plan, its card, its booking alerts or its recap say something wrong: a cancelled show with no warning, alerts for a stay's old dates, shows missing from an old recap, a show that vanishes when marked Went, a dinner mistaken for a show, a booked run at midnight, a card that drops past days, and places moved to a stay that's over. No schema change.

Takes `docs/bugs.md` **cancelled-booking**, **moved-stay-alerts**, **recap-loses-shows**, **went-vanishes**,
**dinner-swallowed**, **booked-run-midnight**, **stays-card-past-days** and **didnt-get-to**. The failing tests are in the
[2026-12-24 bug hunt](../../reviews/2026-12-24-bug-hunt.md), `HuntTimeAndTripTests`. Move each into the suite for its type and
see it fail first. Leave out `awayTripKeepsItsLastDay` and `homeCommitmentBlocksItsLastDay`: they were jon-platform's.

One dispatch, one PR. Every fixture is invented.

- [ ] Dispatch 1 — D1 to D8

## Decisions

1. **cancelled-booking.** `WhatsOnItem`'s badge is worked out in one place, used by `WhatsOnProjection.items` and
   `StayPlanProjection.bookings`. On the trip only a **booked** show gets one, and only **Cancelled** or **No longer
   listed**: Sold out says nothing about a show we hold tickets to. The booking row in `StayPlanView` draws it in orange
   under the venue line, as `ListingRow` does. `StayGlance.Item.booking` gains `badge: String? = nil`, and the card shows
   the badge before the title ("Cancelled · The Invented Few"), in its accessibility text too.
2. **moved-stay-alerts.** One function gives a pin's day within its stay, or nil when the day falls outside
   `Stay.dayRange`. `StayPlanProjection`, `BookingOpening.all`, `StayOpenings` (both its uses of `item.day`) and
   `GotItDraft` all use it, and the pin's edit sheet in `StayPlanView` opens with `planned.day`, not `planned.item.day`. The
   departure day is within the stay. Nothing rewrites the stored day, so moving a stay back restores it.
3. **recap-loses-shows.** `StayRecap.make` also takes the taste records and the sources, with no default values, so a caller
   can't leave them out. A record stands in for a listing only when no listing passed in has its source's registry ID and its
   stable key. Went records become shows and interested ones become Got away, by the dates and rules listings follow
   now. `Show` and `GotAway` carry a title and an optional listing. A row with no listing is plain text with no
   link, since there's no detail to open. Both callers pass the household's records. The two hunt tests that call `make`
   need the new arguments.
4. **went-vanishes.** `StayPlanProjection.bookings` and `StayCalendarProjection`'s `listed` take `.went` as well as
   `.booked`. The show stays on its day and keeps its calendar match, and isn't offered **Mark booked**.
5. **booked-run-midnight.** `bookings` leaves out a listing with a `closesAt`; Running already shows it. The calendar's
   "already booked" check (`latestReactionIsBooked`) then has to look in `plan.running` too. Without that, an event on
   opening night offers Mark booked for a run that's booked already.
6. **dinner-swallowed.** Listing names match on whole words, through `containsWords`, as places do (ADR-0019 Amendment 2 D3).
   Nothing else about listing matching changes. If an existing matching fixture changes its result, stop and ask.
7. **stays-card-past-days.** The Stays screen reads the calendar from the current stay's arrival when we're in one, else
   from today, and `dayCount` counts from that same day. Work out the span in `BrightLightsPlaces`, where it can be tested.
   **Only the stay cards see the earlier events.** Away trips, suggestions, home commitments and When to come next get
   the events whose last day is today or later, which is what they get now.
8. **didnt-get-to.** One function finds the stay to move places to: the first that arrives after this one ends and hasn't
   itself ended. A stay we're in now counts. `StayPlanProjection.nextStay` and `moveNotGotToNextStay` both use it.

## Tests

The hunt's eight tests for these labels, plus:

- A sold-out booked show has no badge on the trip, and neither does a cancelled one marked Went.
- Got it: a pin whose day fell outside the moved stay starts on a night of the new dates. The existing departure-day case
  still passes.
- Recap: a went show whose listing is still here counts once; an interested record with no listing is in Got away; a kept
  or passed one is in neither.
- A calendar event on a booked run's opening night matches it with no offer.
- The span: during a stay it starts on arrival; between stays, today; an away trip that ended yesterday isn't listed.
- No stay ahead: `nextStay` is nil and nothing moves.
- `StaysUITests`: a cancelled booked show says Cancelled on its day, seeded under its own launch argument.

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16).

**Device pass:** none. Every check here is pass or fail, and a test holds it.
