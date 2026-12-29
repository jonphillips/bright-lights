# Effort — Coming up says it once, and my own New York calendar

Status: Ready
Summary: Coming up shows a restaurant's next booking opening once, not once per stay; Trying for a table rows get Got it and Not this time as buttons; and a waiting row can be added to the calendar. Then a second calendar, for one person's New York events, is read beside the shared one. No schema change.

**Implements:** [ADR-0025 Amendment 1](../../decisions/0025-try-for-a-table.md) (S1) and
[ADR-0019 Amendment 3](../../decisions/0019-the-calendar-and-stays.md) (S2). Read the amendment for the slice you're building.
Each slice is one dispatch and one PR, in this order. S1's PR sets `NEXT_UP.md` to S2.

- [x] **S1** — Coming up
- [x] **S2** — My New York calendar

## S1 — Coming up

**Where:** `WhatsOnScreen` in `BrightLights/AppContainer.swift` (`mixedDeadlines`, `bookingOpeningRow`, `tableTryRow`),
`TableTryViews.swift`, and `StayOpenings`, `TableTry` and `BookingCalendarPlan` in `BrightLightsPlaces`.

1. **The choice of rows is a pure function** beside `StayOpenings`, not in the view. From the openings and `now` it gives:
   - **waiting:** per place, the one with the earliest opening still ahead, across `pinned` (`!hasPassed`) and `tries`
     (`nextOpening`). A tie goes to the stay that arrives first.
   - **open:** pinned openings that have passed and are still shown (`isShownInComingUp`), as today.
   - A try with some nights open and others waiting is never dropped for another stay's row.
   - `openTries` (nothing left to wait for) stay in their own section, as today.

   `reconcileBookingCalendar` and the stay's plan keep using `StayOpenings` directly, so no event or plan row changes.
2. **Trying for a table rows** get **Got it** and **Not this time** as small bordered buttons under the text, calling the same
   `TableActionsModel` methods as the swipe. The swipe and context menu stay. Tapping the text still books, or opens the
   place. Buttons can't sit inside a `Link` or `NavigationLink` row: make them siblings, as `StayTableSection`'s
   **Try after all** row does.
3. **Add to Calendar,** iOS only, on waiting rows of both kinds:
   - The event is the one `BookingCalendarPlan` would write for that row. Make its event builder reachable for a single
     opening rather than writing the title, notes and alerts again. For a try it's the **next** opening and its first night,
     which may not be the stay's first night.
   - Present `EKEventEditViewController` with that event, through a `UIViewControllerRepresentable` beside
     `CalendarEventDetail`. It needs no calendar access. The delegate dismisses it on save, cancel and delete.
   - One sheet for the screen, held by one optional value, not one per row.
4. **The calendar mark.** With full access, read every calendar `calendarReader.calendars()` returns, from now through the
   last waiting opening, and keep the events that carry `BookingCalendarPlan.marker`. A row is marked when one starts at its
   opening and has its event's title. Matching is a pure function over the read. Read when the screen appears, when the app
   comes forward, when the waiting rows change and when the editor closes. The mark is `calendar`, labelled "On your
   calendar", where the button was. Never ask for access here: without it, every waiting row has the button.
5. On a narrow row the button goes under the text rather than squeezing it.

**Tests.** Package: three stays and one restaurant give one waiting row, the first; settling that stay brings up the second;
a place pinned to an open night and to a later stay gives one open row and one waiting row; a pin and a try for the same
place share the one waiting row; a monthly rule that opens two stays at once gives the earlier stay; a partly open try is
kept; the single-opening event equals the reconciler's for a pin and for a try's first night; the mark needs the marker, the
title and the time. `StaysUITests`: with `-BrightLightsTableTryUITest`, tap **Not this time** in Coming up → the row goes, and
the stay's plan offers **Try after all**.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**S1 device pass**

- **coming-up-once:** (feel) TestFlight, iPad. Coming up → I Cavallini and The Four Horsemen each have one row still to open. On a Trying for a table row tap Not this time → it goes. On a waiting row tap Add to Calendar → the editor is filled in → Add → the row shows a calendar mark. Tell the architect whether the buttons read as part of the row, and whether you miss the later stays' openings.

## S2 — My New York calendar

**Where:** `ReadCalendarSettingsRow` in `SettingsView.swift`, `StaysView.swift` (`readCalendar`, `timeline`, `suggestions`,
`nextWindows`), `StayPlanView.swift` (`readStayCalendar`, `calendarTintHex`), and `StayCalendarSuggestions`,
`HomeCommitments` and `AwayTrips` in `BrightLightsPlaces`.

1. **Setting:** a second row, **My New York calendar**, under Read from: same toggle, access request and picker, stored in its
   own app-storage key. Reuse one row view for both. Footer: "Everything on it counts as New York: it shows on your stays'
   days, and never as a trip or a reason not to come." Each picker leaves out the calendar the other one uses.
2. **One value for the pair,** pure, in `BrightLightsPlaces`: made from the two `CalendarRead`s, it gives
   - `all`: both sets of events, an event in both once, as the shared calendar's. Same event means the same
     `StayCalendarProjection.dismissalKey`;
   - `shared`: the first calendar's events only;
   - the color for each event, from its own calendar;
   - which one couldn't be read, and why. "Not chosen" is a problem only when neither is chosen.
3. **Who gets which:** `StayCalendarProjection`, the trip map and `StayCalendarSuggestions` get `all`. `AwayTrips` and
   `HomeCommitments` get `shared`. That split is what keeps Jon's own events from reading as trips or ruling out weeks.
4. **Offers:** `staySpan` skips its `mentionsNewYork` test for an event from the New York calendar. Its length guard and the
   flight rules don't change.
5. **Both screens reload** when either choice changes, and when the app comes forward, as they do now for one.
6. **One unreadable:** the other's events show, and one line names the calendar setting that failed.

**Tests.** Package: the pair (both, either, neither, one failing, a duplicate, colors); a busy event with no place name on the
New York calendar rules out no week and a multi-day one is no trip, while the same events on the shared calendar still do both;
an untitled-for-New-York three-day all-day event offers a stay only from the New York calendar. `SettingsUITests`: turn the
second row on with `-BrightLightsCalendarUITest`, pick a calendar → its name shows, and the first row's picker no longer lists
it. `StaysUITests`: give the test reader a second calendar's event on a stay's day → the stay's plan shows it beside the shared one.
Today the test reader returns the same events whatever calendar is asked for: make it answer by ID.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**S2 device pass**

- **my-new-york-calendar:** (risk) TestFlight, your iPhone. In Calendar, make a calendar with one event on a day of the next stay and one busy event on a day between stays. Settings → Errands and calendar → My New York calendar → pick it → the stay's plan shows the first event in that calendar's color, beside the shared calendar's → Stays shows no trip for the second, and When to come next doesn't rule out its week. Turn it off → its events go and the shared ones stay.
