# ADR-0005: Rounds — a due-list of sources, captured in the in-app browser while Jon reads

*Status: accepted — 2026-11-18 (PR #3). Summary: Sources the Mac can't read, and automated sources that are failing, appear in
**Rounds**: a checklist ordered by how overdue each one is. Tapping a source opens it in the persistent in-app
browser, which captures the listings on every page Jon views on that source's site through the same extraction
engine. Looking is capturing.*

*Amended 2026-12-28 (Amendment 8, below, proposed): reading never holds up a round. A read keeps going when Jon
leaves its page, coming back to a page doesn't read it again, and Next and Round done always work.*

*Amended 2026-12-20 (Amendment 7, below, proposed): looking counts. Leaving a manual source with Next marks it
checked, Capture always reads the page on screen, MultiCapture is its own step, and a capture that finds nothing
says why.*

*Amended 2026-12-19 (Amendment 6, below, proposed): a round is Next, look, Next. Next walks the list in order and
skips what this round already opened, screening waits for one review at the end, and Done moves to a menu. With the
panel open on iPad, the empty page is a summary rather than a second copy of the list. Healthy rows say nothing.*

*Amended 2026-12-16 (Amendment 5, below, proposed): the Capture list shows every source, with the ones the mini
reads last, and each row says in words what state its source is in. Decision 1's due-list is its top part.*

*Item 5 is narrowed by [ADR-0016](0016-map-search-and-the-share-sheet.md) (2026-12-05): places come in from the
share sheet, and listings still don't.*

*Amended 2026-11-30 (Amendment 4, below): on iPad and Mac the browser gets the width while a page is open, and
logging in to a site stays in the page, with Passwords' AutoFill where WebKit offers it. The app still never
handles credentials.*

*Amended 2026-11-20 (Amendment 3, below): Jon can fix a source's start page from the Capture tab, and flag a
source that isn't working, without a registry change. The registry never overwrites either one.*

*Amended 2026-11-20 (Amendment 2, below): Rounds becomes the **Capture** tab. The browser is the tab, and the
list of sources due is a panel beside it, so a round is look, capture, Next. Every way into the browser leads to
that one tab.*

*Amended 2026-11-19 (Amendment 1, below): a source can declare a **capture helper**, a small bundled script that
reveals the rest of the listings or reads data the page already holds. A helper only does what a reader could do
with a few clicks. On a blocked source it runs only in Jon's visible browser session.*

## Context

The survey left six core sources that need a manual check: Comedy Cellar (reCAPTCHA), Town Hall (403 on its data),
92NY (a bot challenge on its robots file), LIVE from NYPL (a JavaScript-only page), Playbill and Oh My Rockness.
The Public Theater and the NYT block automated requests; the Public is a manual source in `registry.json`. Several of these are Jon's favorites. A person in a real browser
passes all of them legitimately. Jon asked for a checklist that reminds him which sources to look at, and for capture
while he's looking.

Both sibling apps already capture from an in-app browser through `WebExtractorKit`:

- **Yes Chef ADR-0009:** the WebKit session persists, so Jon logs in once and browses freely. Capture reads the
  rendered DOM. The app never stores credentials. The browser is a new way to fetch, not a new way to write.
- **Galavant ADR-0025:** a persistent, full-screen browser on `WebPage` with an address bar, rendering at panel width
  so sites serve their desktop layout.

## Decision

1. **Rounds is a list of the sources due for a look.** A source is due when it's manual and its last capture is
   older than its cadence, or when it's automated and failing (ADR-0003, point 6). Order: overdue during a stay first,
   then by how overdue. Each row shows the time of the last capture and the listing count. In M1 the reminder is a
   badge on Rounds; notifications come later, if wanted.
2. **Tapping a source opens the persistent in-app browser** (`WebExtractorKit` `WebPage` engine, Galavant ADR-0025
   style) at the source's calendar URL. The WebKit data store persists, so a passed challenge or a site login holds,
   and the app never sees credentials.
3. **Passive capture.** When a page finishes loading on one of a source's registered hosts, the browser reads
   `currentDOM()` and runs the extraction engine (ADR-0004). A small chip confirms it ("14 listings from Comedy
   Cellar"), and a save that includes the source's main calendar page marks the source as checked. A **Capture**
   button does the same thing on demand, for any page.
4. **Same engine, same upsert.** Browser captures go through ADR-0004 and ADR-0002's change-only upsert, with
   provenance set to `browser`. On a host that isn't registered, capture does nothing unless Jon assigns the page to
   a source.
5. **The Safari share extension is deferred.** The in-app browser covers Rounds. A share extension (Galavant's
   preprocessing-JavaScript pattern, which delivers Safari's DOM) is an M2 option for pages Jon finds while browsing
   elsewhere.

## Consequences

- The model rung (ADR-0004) runs on whichever device captures, so iPad and iPhone need Jon's key through iCloud
  Keychain too, as `LLMClientKit` already provides.
- Rounds keeps the app working when sites change: a broken adapter becomes a checklist item, not a silent gap.
- Passive capture only ever runs on pages Jon chose to open. That's personal browsing, not scraping.

## Amendment 1 — capture helpers (2026-11-19)

### Context

`currentDOM()` already reads a page after its own JavaScript has run, so a JavaScript-only page (LIVE from NYPL)
needs no extra code. Some pages still hold back listings: UCB shows about 17 days and puts 69 more events behind a
WP Grid Builder "Load more" control (`open-questions.md`), and other calendars page by month or lazy-load as you
scroll. Some pages also carry their listings as JSON in the page itself, which is sturdier to read than the layout.
`WebBrowserView` already runs injected JavaScript (its opt-in consent clicker), so running a script per source uses a
mechanism that already exists. The rule from PRODUCT.md and ADR-0003 point 4 still holds: never get around a CAPTCHA,
challenge, login or 403.

### Decision

1. **A source can declare a capture helper** (registry `capture_helper`, `Source.captureHelper`), named like an
   adapter so related sites can share one. Helpers are `.js` files bundled with `BrightLightsLibrary`, one per name.
   A source without a helper captures exactly as before.
2. **A helper does one of two things, or both:**
   - **Reveal:** click a named control on the page ("Load more", "Next month", "Show all dates") or scroll to the
     end, and wait for the page to grow.
   - **Read:** return the listings data the page already holds (inline JSON, a `window` state object), or the
     event-list part of the DOM with navigation and ads removed.
3. **A helper only does what a reader could do on that page with a few clicks.** It may click and scroll on the
   current page, and read the DOM and data the page has already loaded. It may not call `fetch` or XHR itself,
   navigate to another URL, fill in forms, read cookies or storage, or touch a challenge widget. Limits:
   - At most 5 reveal steps per run (a source can lower this, not raise it).
   - At least 1 second between steps, to match ADR-0003's politeness rules.
   - It stops as soon as it sees a challenge (a reCAPTCHA, hCaptcha or Turnstile frame, a Cloudflare challenge
     page), when the page doesn't grow after a step, or when the control is gone.
   - It returns what it has so far and reports why it stopped: `done`, `limit`, `noGrowth`, `noControl` or
     `challenge`.
4. **Where helpers run depends on the source, not the device:**
   - **Manual sources** (blocked to automated requests): only in the in-app browser, on a page Jon opened, while
     it's on screen. Reveal steps run on the source's listing page during passive capture. The chip shows their
     progress, and Jon can stop them. On other pages of the source, only read helpers run.
   - **Automated sources:** also in the Mac's headless render (ADR-0003 point 5). There they apply only to a page
     that loaded with no challenge, and each reveal step counts as a request under ADR-0003's rate rules. A
     `challenge` stop counts as a failed check (ADR-0003 point 6). The headless fetcher keeps its fresh,
     non-persistent data store, so a challenge Jon passed in the browser is never reused unattended.
5. **The helper's output goes into the same extraction engine** (ADR-0004) as just another document: HTML for the
   usual ladder, JSON for a declared adapter. Helpers don't add a rung. The engine stays pure. The stop reason and
   step count go into the check's warnings and log, so a broken helper shows up. The model-call ration hashes the
   helper's output, so a trimmed event list changes the hash only when listings change.
6. **A helper never makes capture worse.** If it throws, times out (10 seconds overall) or returns nothing, capture
   falls back to plain `currentDOM()`.
7. **`WebExtractorKit` gets one generic seam:** an optional after-load script on `RenderedDOMFetcher.Options`, whose
   result is returned with the document. The package stays domain-free, and the browser side needs no package change
   because the host already holds the `WebPage`.
8. **Tests:**
   - Each read helper is tested against its source's saved fixture, loaded in a `WebPage`.
   - Each reveal helper is tested for its stop conditions against fixtures with the control removed or with a
     challenge frame added.
   - Live reveal runs are opt-in tests and never part of `check-drift`, like the model rung.

### Consequences

- **UCB comes first.** Its first dispatch also answers the open question: does the rendered page load more without
  a challenge? If "Load more" returns a 403 or a challenge inside the page, the helper stops at `noGrowth` or
  `challenge`, and UCB stays at first-page depth. Nothing works around it.
- Helpers for manual sources get added from experience: after a few Rounds show where plain capture misses
  listings, not in advance. S5 ships plain capture.
- Helpers are per-site code and will break when sites change, as adapters do. Rule 6 makes a break degrade to plain
  capture, and rule 5 makes it visible.
- Reading a source more deeply also helps the open question on marking one-page sources `missing`.

## Amendment 2 — the Capture tab (2026-11-20)

### Context

S5 built Rounds as decision 1 and 2 describe: a list, where tapping a source pushes the browser over it. On the iPad
during the S5 device pass, Jon found that slow for a round. Each source needs a Back to get to the next one, and the
browser was also pushed from Sources and from a listing's Tickets link. That put the one persistent `WebPage` on
several screens at once on iPhone, which is fragile. Jon asked for a Capture tab that is the browser, with the list
of sources to capture close at hand.

### Decision

1. **Rounds becomes Capture.** It's a tab on iPhone and a sidebar row on iPad and Mac, and it keeps the badge
   (decision 1).
2. **The browser is the tab's main view.** The list of sources from decision 1 is a panel beside it that Jon can
   show or hide: a side column on iPad and Mac, a sheet on iPhone. When no page is open, the browser shows the
   same list on its empty page.
3. **A round is look, capture, Next.** **Next** opens the next source on the list, so Jon never leaves the
   browser during a round.
4. **One browser, one place.** Sources' **Open in browser** and a listing's **Tickets** switch to the Capture tab
   and load the page there. Nothing else shows the browser.
5. Capture itself doesn't change: passive and explicit capture, matching, the ration and the chip stay as
   decisions 3 and 4 and the S5 brief describe them.

### Consequences

- The M1 S5 device gate runs on the Capture tab ([efforts/archive/capture-tab.md](../efforts/archive/capture-tab.md)).
- On iPad, Jon can hide the app's sidebar to give the browser more room, since the panel holds the list.

## Amendment 3 — fixing a source from the app (2026-11-20)

### Context

In the S5 device pass on the Capture tab, some sources opened on the wrong page, and some captured nothing. Fixing
either one takes a registry change and a new build. An edit in the app wouldn't survive anyway: each launch's
`syncFromRegistry` writes the registry's `listing_url` back onto every source. A wrong start page also has a hidden
cost. A source is marked checked only by a capture on its listing page (decision 3), so a source whose start page is
wrong never leaves Due.

### Decision

1. **A start page set in the app.** `Source.startPageURL`, synced, is optional. When it's set, it replaces the
   registry's `listingURL` everywhere a source's page is used:
   - where the Capture tab opens the source;
   - in the listing-page match that marks a source checked;
   - in the Mac's check. A `feedURL` still comes first there, as it does today.
2. **Set from the page itself.** In the Capture tab, on a page of the current source, **Use as start page** saves
   the page's URL. It's offered only on the source's registered hosts, so capture's host rule (decision 4) still
   holds. Sources' detail shows the start page, marks it "set in the app", and has **Reset** to go back to the
   registry's.
3. **The registry never writes these fields.** `syncFromRegistry` leaves `startPageURL` and the flag alone. When
   the registry's `listing_url` catches up with a start page set in the app, sync clears `startPageURL`, since the
   registry now agrees.
4. **A flag for "this isn't working".** `Source.flaggedAt` and `Source.flagNote`, synced. **Flag** (Capture tab
   and Sources) takes a short note, such as "opens on the homepage" or "captures nothing". A flagged source shows a
   flag in the Capture panel and Sources, and Sources lists flagged sources first. **Unflag** clears both. The flag
   changes nothing about checking or due dates. It tells the architect which sources need an adapter, helper or
   registry fix, and the check report carries it ([efforts/archive/check-report.md](../efforts/archive/check-report.md)).

### Consequences

- The registry stays the source of truth for everything else. A start page Jon sets is a quick fix until the
  registry catches up, and a flag is a to-do for the architect.
- Three synced columns on `Source`, added to the Development schema.

## Amendment 4 — room to read, and logging in (2026-11-30)

### Context

Jon's screenshot of the Times' restaurant list in the Capture tab (ADR-0011) showed the browser on an iPad in
landscape getting half the screen. The app's sidebar took a quarter and the Due panel another quarter. Amendment 2
said Jon could hide the sidebar by hand, and in practice that's a step every time. The Due panel opens on every
regular-width layout, and it stays open after Jon picks a source, though a round only needs it between sources. Jon
also found no Passwords help when he logged in to the Times.

### Decision

1. **A page gets the width.** On iPad and Mac, opening a page in the Capture tab collapses the app's sidebar, and
   picking a source from the Due panel hides the panel, as it already does on iPhone. The empty page still shows
   the list. **Next** and the sidebar and panel buttons work as before, and Jon's last choice of panel holds until
   he picks another source.
2. **The app never handles credentials** (decision 2 holds). A login happens in the page, and the persistent
   website data store keeps it, so it's once per device and site.
3. **Passwords' AutoFill is used where WebKit offers it.** M5 S1 finds out whether the web view offers AutoFill on a
   login form, with the on-screen keyboard and with a hardware keyboard, and enables it if a WebKit setting does.
   If WebKit doesn't offer it, logging in means copying from the Passwords app, once per device. The app doesn't
   fill a form itself, because that would mean holding the credential.

### Consequences

- M5 S1 builds it, with a device pass on the iPad.
- Amendment 2's note about hiding the sidebar by hand no longer applies.

## Amendment 5 — every source, and what state it's in (proposed 2026-12-16)

### Context

Jon, 2026-12-16: "I feel like we need a *much* better sense of what sources are automatically taken care of by the
Mac mini. So Capture should be listing a full set of sources, reminding me at the bottom of the list what's
automatically captured. And is there any better status row?"

Decision 1 lists only what's due. A source the mini reads without trouble never appears in Capture, so about 19 of
the registry's sources are invisible there, and nothing shows that the mini is working. If the mini stopped, every
automated source would quietly age and no screen would say so: an automated source reaches the list only after
three failed checks, and a mini that's off doesn't fail. Each row's facts ("3 days ago · 42 listings") don't say
whether that's fine, and Settings → Sources shows raw values ("Checks nightly · succeeded").

### Decision

1. **The list shows every active source.** Its sections, in order: **Ready to review**, **Needs you** (manual
   sources that are due, and automated ones the mini can't read: decision 1's list, in its order), **Up to date**
   (manual), and last **The mini reads these**, every automated source not in Needs you. **Next** and the badge
   still cover only Needs you.
2. **The mini section's header says when the mini last read anything**, the latest check across its sources: "The
   mini reads these · 19 · last read 3:10 AM". When that's more than two days ago, the header says so in orange
   ("Nothing read since Mon 3:10 AM. Is the mini running?"). That's the mini's heartbeat, with no new record.
3. **Each source has one status, a pure function** over the source, its listings, the stays and the time, shown in
   words as the row's first line: up to date, due, behind (automated, not read in more than twice its cadence),
   failing (with its note in full), or empty (read, with no shows). The second line is facts: when it was last
   read, how many upcoming shows it holds, how far ahead they go, and how many fall in the current or next stay
   (Amendment 1 of ADR-0008 decides which stay).
4. **Settings → Sources uses the same status**, so the two screens never describe a source differently.

### Consequences

- No schema change: every fact is a stored field or a count over stored listings.
- A behind source stays in the mini section rather than raising the badge. A mini that's down makes all of them
  behind at once, and the fix is the mini, which the header names, not capturing 19 sites by hand.

## Amendment 6 — Next, look, Next (proposed 2026-12-19)

### Context

Jon, 2026-12-19, with a screenshot of Capture on the iPad and no page open: "How could we both make this slightly
more elegantly designed … and then make the actual workflow more efficient … how better for me to just
next->next->next on the needs you". What the screenshot and the code show:

- **Next doesn't walk the list.** `RoundsProjection.next(after:)` returns the first source in Needs you that isn't
  the current one. A source Jon opens and leaves unchecked stays first, so Next from the second source goes back to
  it. A test pins that behavior.
- **Screening interrupts the round.** When a capture brings in new listings, the bar makes Review the prominent
  step ahead of Next, so each source with something new costs a screen before Jon can move on.
- **Done is usually redundant.** A capture that includes the source's listing page already marks it checked
  (decision 3). Done matters only when it didn't, and it sits on the bar for every source.
- **The list appears twice.** On iPad with the panel open and no page, the empty page and the panel show the same
  list side by side.
- **Every healthy row repeats itself.** "✓ The mini reads this · nightly" is on every row of the mini's sources,
  whose section header already says so, and "0 in Jan 3–8?" is on most rows.
- **With no page open, the bar is four disabled buttons** and grey text, "Choose a source to begin the round".

Jon settled two points: Next stays manual (a round never moves on by itself), and everything new gets reviewed,
not only listings in a planned stay (ADR-0006 Amendment 1).

### Decision

1. **Next walks Needs you in order and skips what this round has opened.** A round is the set of sources opened
   from Capture since it began. Next opens the first source in Needs you, in its order, that the round hasn't
   opened. When none is left, it reads **Round done**. Opening a source any other way, from the list or Sources,
   also adds it to the round. The round lives in memory on the device: it begins with **Start round** (decision 4)
   or when Next is pressed with nothing open, and it ends when the app quits.
2. **Next is the round's one prominent button** whenever a source is open and nothing is reading. Review is no
   longer a step in front of it. The bar holds **Capture** (or MultiCapture), **Review N** when the open source has
   new listings, **Next**, and the source's menu. Review N still opens that source's screen (ADR-0006 Amendment 1,
   decision 5), and whatever Jon doesn't review there waits in Events to Review.
3. **Done becomes Mark checked, in the source's menu,** for a manual source that isn't checked. The row swipe
   action stays. **Import list** and **Update list** stay on the bar only when no source is open or the page is a
   list's page. Otherwise they're in the menu.
4. **With nothing open, the bar is one button,** **Start round · N** (N is Needs you's count), or **Nothing needs
   you**, disabled, when it's empty. The grey line says "N sources need you · M events to review".
5. **The empty page is a summary when the panel shows the list.** On regular width with the panel open, the empty
   page holds the stay ribbon, the line from decision 4, **Start round**, and **Review M**, which opens Events to
   Review. Where the panel is hidden or is a sheet (iPhone), the empty page keeps the list, as today.
6. **Ready to review becomes one row** at the top of the list: "M events to review", which opens Events to Review.
   The sources it held go back to their own sections.
7. **A healthy row says nothing about its status.** In Capture's list, a source the mini is reading
   (`SourceStatus.reading`) has no status line, since its section's header says it. Every other status keeps its
   line. Settings → Sources still shows every status, so Amendment 5 decision 4 holds: where both screens show a
   status, it's the same one.
8. **A row's facts drop a zero.** The facts line leaves out the stay count when it's 0, on both screens.
9. **A keyboard shortcut for Next:** ⌥⌘→, as Safari's next tab, so it doesn't collide with text editing in a page.

### Consequences

- No schema change. The round is device-local and in memory, so two devices never share one.
- `next(after:)` and `nextStep` change meaning, and their tests change with them.
- A round with new listings at several sources ends with one review in Events to Review, not one per source.

## Amendment 7 — looking counts (proposed 2026-12-20)

### Context

Jon, 2026-12-20, dogfooding a round on the iPad, with three screenshots:

1. "MultiCapture seems already defined and I don't know how to say 'Capture this page, dammit' … or even how to add
   a page to a multicapture." On Comedy Cellar, with its day picker set to a stay day, the bar offered only
   MultiCapture. Capturing the page on screen was a long-press on that step, and adding a page lived only in the
   source's settings.
2. On Oh My Rockness's Popular page: "this list view has a lot of relevant information on it that would be nice to
   be able to capture a bunch of events at once." Capture said "no listings on this page".
3. "I went through these by clicking Next for each and I scanned and if I didn't see anything worthwhile I didn't
   bother to capture. So it would be nice to mark them as done once I visit."

What the architect found:

- **A list page already captures a bunch at once, and this one failed.** Oh My Rockness's rows name only artists,
  with no event title. The model rung drops a row without a title, so the page yields nothing. The mini's snapshot
  shows its last capture, on 2026-12-11, noted "Dropped 27 model listings with no title". The bar showed none of
  that, only "no listings on this page".
- **Looking didn't count.** A capture marks a source checked only when it's of the source's listing page and finds
  listings (decision 3; `BrowserCapture`). Jon's round looked at every source, and each still read "Due · last
  captured 2 weeks ago". Amendment 6 moved Done into the source's menu as Mark checked, where a round never sees it.
- **Comedy Cellar's day picker doesn't change the URL.** The page loads today's lineup, and choosing a day fetches
  that day's lineup through the page's own script. So no MultiCapture page can hold "Tuesday, January 5": the way
  to capture a stay day is to pick it and capture the page on screen.

### Decision

1. **Leaving a manual source with Next marks it checked.** When a round moves on from an open manual source that's
   in Needs you, by **Next** or **Round done**, the source is marked checked, as Mark checked does, with the note
   "Looked in a round". Jon looked, which is what a manual check is. An automated source the mini can't read isn't
   marked: the mini's failure is still real, and only a read clears it.
2. **Round done is a button on the last source.** It marks that source (decision 1) and ends the round. It's
   disabled only while something is reading.
3. **Capture always reads the page on screen.** The bar's Capture step is there for every open source. When the
   source has capture pages, **MultiCapture** is a second step beside it, and the long-press on it goes.
4. **Adding a page is on the source's menu.** **Add this page to MultiCapture** appears when the page belongs to
   the source and isn't already one of its pages, with a confirmation that names the count ("Added to Comedy Cellar ·
   2 pages"). Settings keeps its list.
5. **A model row with no title takes its artists.** When the model returns a row with performers and no title, the
   title is the performers joined with ", ", the way an aggregator prints them. The model's instructions say so too.
   A row with neither is still dropped. This is ADR-0004's deterministic check on model output, widened by one case.
6. **A capture that finds nothing says why.** When a capture yields no listings and isn't one the mini reads, the
   status line adds the capture's first warning: "Oh My Rockness NYC · no listings on this page · Dropped 27 model
   listings with no title".

### Consequences

- No schema change. Decision 1 writes the fields Mark checked already writes.
- A source Jon skips past without looking still gets marked. That's the cost of not asking, and the source comes due
  again at its cadence.
- Comedy Cellar's stay days are captured one at a time: pick the day, Capture. A capture helper that steps its day
  picker is in `open-questions.md`, to decide after a few rounds.

## Amendment 8 — reading never holds up a round (proposed 2026-12-28)

### Context

Jon, 2026-12-28, on Upright Citizens Brigade in a round: "if I click on a link to see detail about a show and go back
to the main screen, it has to 'Read' again which kinda locks things up for me … sometimes I can scan the page faster
than Reading takes, so it would be nice if the Done button was not disabled."

What the architect found in the code:

- **Leaving a page throws its read away.** Passive capture runs inside a task that every navigation cancels. Opening a
  show before the calendar has been read cancels that read, and Back starts it from nothing. When the page needs the
  model, that's a second paid call for the same page.
- **A finished read can repeat too.** `BrowserCapture`'s cache is keyed by the page's text, so a page whose text
  differs at all between loads is read again.
- **One flag covers every read.** `BrowserModel.isReading` disables Capture, MultiCapture and Next. The show's own page
  is read as well, so the bar stays disabled through both.

### Decision

1. **A read belongs to its page, not to the screen.** Once the page's text is in hand, the read runs to the end and
   saves its listings, wherever Jon has gone since. Two requests for the same page text share one read.
2. **Coming back doesn't read again.** A page read in the last 30 minutes, or still being read, isn't passively read
   on return. The status line shows that read's result, or "Reading…". **Capture** still reads the page on screen
   whenever it's tapped (Amendment 7, decision 3), since a page can change without its URL changing.
3. **Next and Round done work while a page is being read.** This replaces "disabled only while something is reading"
   in Amendment 7, decision 2. **Capture** is disabled only while the page on screen is being read. A MultiCapture walk
   still disables all three, because it's driving the browser, and it has its own Stop.
4. **What's still being read is said, and so is a failure.** After Round done, the status line reads "Round done ·
   still reading 2 pages" until they finish. A read that fails after Jon has left its page puts its source's name and
   reason on the status line, so leaving early never hides a failure.

### Considered and rejected

- **Not reading show pages.** They often carry a time or a price the calendar lacks. Once a read holds nothing up,
  the only cost is the call.
- **Cancelling the read on Next.** The listings on a page Jon looked at are the point of the round.

### Consequences

- No schema change. Reads and their results are in memory and end with the app.
- Next marks the source checked as before (Amendment 7, decision 1). A read that finishes later writes its own note over
  that one.
