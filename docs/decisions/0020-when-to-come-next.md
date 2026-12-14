# ADR-0020: When to come next — the app scores each possible week from what's only on then, the calendar rules weeks out, and a tap adds the stay

*Status: proposed — 2026-12-12. Summary: the Stays screen answers PRODUCT's third question, "When should we come
next?", with up to three **candidate weeks**, each with its reasons ("Feb 9–15 catches A, B and C; staying through
the 16th adds D"). The app scores the weeks itself, without a model: a week is worth the things we'd want that are
**only on then**, weighted by our reactions and the taste counts. Home commitments on the chosen calendar rule
weeks out (ADR-0019's reader). A candidate is never a stay until someone taps **Add this stay**. This settles
`open-questions.md`'s "Window scoring" in favour of the app.*

## Context

PRODUCT has asked three questions since M1: what's on while we're here, what's coming up, and when we should come
next. The first two shipped in M1. The third was labelled M2, then passed over through M11. `BRAINSTORM.md`
(2026-11-18, "Suggesting when to go") set its design points, which still hold:

- **Weight what's specific to the week.** A three-month run doesn't favour one week over another unless it closes. A
  one-night talk, a taping or a closing week does.
- **Only listings announced in advance can choose a week.** Comedy lineups go up days ahead, so nightly sources are a
  constant background, not a reason to pick one week. Season sources do the choosing, so each source's horizon
  matters. The survey measured them: Bowery Ballroom, Brooklyn Steel, The Stand, New York Comedy Club, Caveat and
  Atlantic Theater name dates more than eight weeks ahead, and Bell House and The Greene Space about four.
- **Home life limits the options.** Commitments on the calendar rule some weeks out.
- **The app suggests and people decide.** Two or three candidates with reasons, never a booked stay.

What's there now: the taste counts score any listing from keep rates (`TasteCounts`, ADR-0010); reactions are
household state; seasonal places have a `when` (ADR-0007); `WhatsOnProjection` already counts the stays before a
run closes; and M11 reads one chosen calendar live, recognizing flights and New York events (ADR-0019).

The open question was whether a chat model should reason over the candidates through MCP tools. The house rule is
deterministic first (jon-platform `ai-model-access.md`): ranking weeks by weighted counts is arithmetic, and a model
would only add cost and variance.

## Decision

1. **The app scores the weeks.** A pure projection, `NextStayWindows`, in `BrightLightsTaste` (it needs
   `TasteCounts`). No model, no schema change, nothing stored. Every device works it out from shared data, so Jon's and
   Wendy's agree, except for what their own calendars rule out (D6).
2. **Which weeks are candidates.**
   - **Length:** the median length, in nights, of the household's past stays with a booked or tentative departure,
     clamped to 4–10. With none, 7.
   - **Range:** windows start from the later of 7 days from today and 14 days after the latest entered stay ends,
     through 120 days from today. A window never overlaps an entered stay. Days are New York days (`StayRules`).
   - Every start day in the range is a window. The three shown are the best non-overlapping ones.
3. **What a week is worth.** The sum of what's in it, each counted once:
   - **A listing**, canonical, not covered, not cancelled or missing, not passed or cleared, starting on a day of the
     window:
     - **Weight by reaction:** booked 5 (tickets for a week with no stay is the strongest signal there is), interested
       3, kept 2.
     - **No reaction yet** (still in Events to Review): its taste-count score (0 to 1), but only when the counts have
       evidence for it (a show, performer or room decided three or more times) and the score is 0.5 or more. A
       source's base rate alone counts zero, or a busy venue's whole calendar would outweigh one booked ticket.
     - **Specific to the week:** a single performance counts in full. From a **nightly** source (the registry's
       `cadence`), one with no reaction counts zero: it's the background. A reaction makes it specific wherever it's
       from.
     - **A run** (`closesAt`) counts only in a week it overlaps that is the **last chance**: it closes before the
       next stay would come, taken as 28 days after the window ends. Otherwise every week has it, and it chooses
       nothing.
   - **A seasonal place** to try (`when` yearly or once), same rule as a run: only in the last-chance week. Weight by
     priority: high 3, normal 1, someday 0.
   - Nothing else counts: no on-sale dates (tickets are bought from home), no place without a season, no weather.
4. **What's shown.** On the **Stays** screen, a **When to come next** section above the list. Each candidate is one
   row: its dates, its score as a short phrase ("3 we'd want, 1 closing"), and up to three reasons, highest weight
   first ("Talk at an invented hall, Feb 11 · only then"; "Invented play, closes Feb 14"). Tapping the row shows every
   item that counted, each opening its listing or place.
   - **Stretch:** when adding one day at either end adds at least 2, the row says so: "Through the 16th adds D."
   - **Add this stay** opens the stay editor filled in, departure tentative, as M11's offers do.
   - **Nothing stands out:** when no window scores 2 or more, the section is one line: "No week stands out yet.
     Little we'd want is announced that far ahead." The app never offers a week for its own sake.
5. **No dismissals.** Candidates are recomputed whenever the data changes; adding a stay or a reaction moves them.
   Nothing to wave off and nothing to store.
6. **The calendar rules weeks out.** With a calendar chosen (ADR-0019 D1), a window is **ruled out** by any event in
   it that is a home commitment: busy, not recurring, not made by Bright Lights, not a New York event (a flight to or
   from New York, or a title or location naming New York, NYC, Manhattan, Brooklyn or Williamsburg, as ADR-0019 D6
   reads them), and not matching a listing or place (ADR-0019 D5's matcher, over every listing, not only kept ones:
   tickets bought outside the app aren't a home commitment). An all-day or multi-day event counts on each of its days.
   Recurring events are left out: a weekly class would rule out every week.
   - Ruled-out weeks aren't candidates. The section's foot says how many were ruled out, "4 weeks ruled out by the
     calendar", and tapping it lists them with the event that did it, so a misread is visible, not silent.
   - Without a calendar, or when it can't be read, the section says so in one line and the candidates stand
     (ADR-0019 D2: not seeing the calendar never hides anything).
7. **Where the code lives.** `NextStayWindows` takes the blocked days as plain input (day → the event's title), so it
   doesn't need `CalendarKit`. The home-commitment recognizer lives beside `StayCalendarSuggestions` in
   `BrightLightsPlaces` and reuses its New York recognizer.

## Considered and rejected

- **A chat model scores the weeks** (the open question's other branch). Arithmetic over counts doesn't need judgment,
  and the reasons are better as the items themselves than as a model's prose. The chat can still read the projection
  later, through a tool, if planning in a chat wants it.
- **The model's keep/clear suggestions as the weight** for listings in Events to Review. They're made only at
  screening and aren't stored per listing until a decision. The taste counts score every listing, now.
- **On-sale dates as a reason.** Tickets go on sale online wherever we are. They belong in Coming up's deadlines,
  which already show them.
- **Every run, by how much of it a week covers.** Every week covers it, so it doesn't choose; it only crowds the
  reasons.
- **Showing ruled-out weeks among the candidates, marked.** It makes the short list long. The count in the foot keeps
  them one tap away.
- **Reading every calendar for commitments.** ADR-0019 chose one. Whether home commitments live there is the device
  pass's question; if they don't, a second choice ("Rule out weeks from") is the candidate.

## Consequences

- No schema change, no sync change, no model calls.
- It's only as good as what's announced: in practice the best four to eight weeks ahead, and thinner beyond. The
  "Nothing stands out" line says so instead of guessing.
- Unscreened listings count, so screening Events to Review sharpens the suggestions, and clearing things removes
  them.
- PRODUCT's Later list loses "Suggesting which week to come next" and gains a line on M12.
