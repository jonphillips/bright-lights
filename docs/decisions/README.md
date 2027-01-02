# Decisions

Settled architecture. Check here before proposing a change, and don't re-litigate. General house decisions live in
jon-platform `docs/adr/`.

| ADR | Decision | Status |
| --- | --- | --- |
| [0001](0001-house-stack-and-targets.md) | The house stack; iPad, iPhone and Mac targets from one XcodeGen project | accepted |
| [0002](0002-shared-data-model.md) | One shared household; listings are synced rows, upserted only when they change; what's deleted, what counts as missing, and when two rows are one show; a booking in a run has a night (Amendment 3, proposed) | accepted |
| [0003](0003-the-mac-checks-the-sources.md) | The app's Mac build on the always-on mini checks automated sources; following an event's own page for its time (Amendment 2, proposed) | accepted |
| [0004](0004-one-extraction-engine.md) | One extraction engine, deterministic first, with a model as the last resort; a date without a time is kept and says so (Amendment 2, proposed) | accepted |
| [0005](0005-rounds-and-browser-capture.md) | Rounds: every source with its state on the Capture tab, captured in the in-app browser while Jon reads; Next, look, Next; looking counts; a source fixed from the app; reading never holds up a round (Amendment 8, proposed) | accepted |
| [0006](0006-screening-and-the-taste-record.md) | Screening: new listings are kept or cleared, and a taste record outlives them; one review across sources (Amendment 1, proposed) | accepted |
| [0007](0007-places-and-the-check-sheet.md) | Places: a map and an ideas list, with one shared standing per place (the check sheet) and an optional season; two places that are one are merged (Amendment 1, proposed) | accepted |
| [0008](0008-the-stay-plan.md) | The stay plan: a list and the days, with errands from Reminders; a screen each for the trip, all visits and possible bookings; a calendar event during a stay is booked, and one in the evening lights its night; what we kept shows by name, and the weeks at home show between visits (Amendment 7, proposed) | accepted |
| [0009](0009-production-and-wendy.md) | Production starts empty; registry writes gated by version; a shared household survives; Wendy joins through a share; one store per environment (Amendment 1) | accepted |
| [0010](0010-taste-suggests-jon-decides.md) | Taste: counts sort a screen, the model suggests keep or clear with a reason, and only a tap decides; taste notes; the suggestion kept beside the decision | proposed |
| [0011](0011-place-lists.md) | Place lists: a published list we follow, every entry a place under our name for it (Amendment 7, proposed), checked by the place's standing, with our score; entries and ratings editable by hand; lists on several pages; a tally across lists; the publisher's icon on each list (Amendment 8, proposed) | accepted |
| [0012](0012-place-pictures.md) | Place pictures: Galavant's image tiers, from a list, the website, a chat or Photos, processed by a lifted `ImagingKit`; the website's pictures found by a lifted `PageImagesKit` (Amendment 1) | proposed |
| [0013](0013-facets-and-labels.md) | Facets and labels: facets are rows, a label belongs to one or none, and the model only suggests against our vocabulary; labels for a whole list (Amendment 2) | proposed |
| [0014](0014-chat-stages-places.md) | Chat stages places: an MCP helper package on the mini reads our vocabulary and stages labeled places for review; the chat also plans; a chat can stage a crowd list, sorted by how many recommended each place | proposed |
| [0015](0015-place-lenses.md) | Place lenses: a saved query with shelves, beside the lists | proposed |
| [0016](0016-map-search-and-the-share-sheet.md) | Search on the map, our places first; places from the share sheet; the store moves into an app group; a shared web page can be added as a kept event (Amendment 1, proposed) | accepted |
| [0017](0017-opening-hours.md) | Opening hours: `WeeklyHours` on a place, read from its website by the Mac at night, a hand edit wins, filtered by what's open; the Mac reads structured hours only (Amendment 1) | proposed |
| [0018](0018-chat-refreshes-places.md) | Chat refreshes places: a chat reads which places are due and stages hours, status, price, ratings and booking rules with sources; Jon accepts a diff, flags first, in one tap, and can undo it; booking openings go on a calendar | proposed |
| [0019](0019-the-calendar-and-stays.md) | The calendar and stays: a chosen calendar read live, nothing stored, shown on a stay's days; matches offer changes only a tap makes; a reservation is one row that can log the visit; a second calendar for one person's New York events (Amendment 3, proposed) | proposed |
| [0020](0020-when-to-come-next.md) | When to come next: the app scores each possible week from what's only on then, weighted by reactions and taste counts; home commitments on the calendar rule weeks out; a tap adds the stay | proposed |
| [0021](0021-where-we-are.md) | Where we are: the blue dot on the Places map and a Near me filter; location is Galavant's ADR-0046 (when-in-use, asked on use, never stored or synced) and never leaves the device | proposed |
| [0022](0022-artists-jon-plays.md) | Artists Jon plays: Vinyl Fever writes an artist file on the mini, the mini matches it to listings by exact name and syncs only the matches; a row says "Jon played 214×", and Likely first puts them first | proposed |
| [0023](0023-the-apartment.md) | The apartment: an address and coordinate on the household, chosen from Apple Maps; a house pin on the maps, and Near the apartment on Places | proposed |
| [0024](0024-getting-home.md) | Getting home: venue locations in the source registry; the trip's evening shows say the walk or transit time home from Apple Maps, and details show both; nothing stored | proposed |
| [0025](0025-try-for-a-table.md) | Try for a table: a switch on a restaurant makes every upcoming stay show when its booking opens, with one calendar event for the first night, until Got it or Not this time; Coming up shows each restaurant's next opening once (Amendment 1, proposed) | proposed |
| [0026](0026-the-look.md) | The look: a booked night is lit; amber means booked only, night blue is the accent, one showpiece card, and system controls everywhere else | proposed |

Status changes to **accepted** when Jon merges the plan PR that proposes it.
