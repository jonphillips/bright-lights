# ADR-0011: Place lists — a published list we follow, every entry a place, and our score on it

*Status: accepted — 2026-11-30 (PR #57). Summary: A **place list** is a list someone else publishes, like the New York Times'
100 best restaurants. Jon imports it from the in-app browser. Every entry becomes, or links to, an ordinary
ADR-0007 place, so the map and the check sheet stay one pool. The list keeps its own layer: ranks, what the list
said, and a **score**, "31 of 100", that is ours together. An entry's check mark is its place's standing, never a
second flag. Lists change (the Times updates its list monthly), so a re-import shows what's new and what left.
Lists get their own screen.*

*Amended 2026-12-06 (Amendment 1, below): an entry also keeps the rating the list prints beside it, such as The
Infatuation's score.*
*Amended 2026-12-07 (Amendment 2, below): when a list's structured data has no ratings, the page's text supplies
them, and its addresses and coordinates help matching.*
*Amended 2026-12-14 (Amendment 3, below): Jon can correct an entry's rating by hand, a re-import that reads no
rating keeps the stored one, and a rating printed as repeated icons is read as a count.*
*Amended 2026-12-15 (Amendment 4, below): a list can span several pages. **Add page to list** adds a page to a list,
each entry remembers its page, and re-importing a page retires only that page's entries.*
*Amended 2026-12-15 (Amendment 5, below): Jon can put a place on a published list by hand, with what the list says
about it, and edit any entry. **Edit Rating…** becomes **Edit Entry…**.*
*Amended 2026-12-19 (Amendment 6, below, proposed): **On several lists**, the places on two or more lists, most
lists first, is the first card in the Lists gallery. It's computed and never stored.*
*Amended 2026-12-30 (Amendment 7, below, proposed): a list shows a place under our name for it, and says what the list
called it only when that's really different. ★ is a tap when editing an entry.*
*Amended 2026-12-30 (Amendment 8, below, proposed): a list shows its publisher's icon, the site icon its page names.*
*Extended 2026-12-13 by [ADR-0014 Amendment 4](0014-chat-stages-places.md#amendment-4--a-chat-can-stage-a-crowd-list-proposed-2026-12-13):
a chat can stage a discussion it read, such as a Reddit thread, as a **crowd list**, sorted by mentions and unranked.*

## Context

Jon asked on 2026-11-30 to point a model at a published list, starting with the Times' "100 Best Restaurants in New
York City", and have its restaurants land in Bright Lights. He then asked to keep the list itself as a layer, with a
check mark for "been to this one" and a sense of how they're doing on it, on its own tab. He settled two things:

- **The score is ours together.** One score per list for the household, not one each.
- **The in-app browser reads the Times under his subscription.** His screenshot of the page in the Capture tab
  showed it loading, logged in.

The same screenshot showed three facts about the list:

- **It changes.** The page says "Updated monthly!", and entries carry a NEW badge.
- **Each entry has a rank, a name, and a line of details:** "100 · Kabab King · Pakistani, Indian · $ · Queens",
  then a blurb.
- **The browser is cramped on iPad.** The app's sidebar and the Due panel take half the width. Logging in also had
  no help from Passwords. Both are about the browser, so ADR-0005 Amendment 4 covers them.

What exists already:

- **ADR-0007 rejected named lists** that Jon and Wendy would make themselves, because filters covered the asks. A
  published list is a different thing. It comes from outside, it's ranked, it changes on its own schedule, and it's
  scored. That rejection stands for lists of our own.
- **Places** (ADR-0007) have one shared standing. "Tried", with any verdict or none, already means "we've been".
- **Galavant ADR-0015** keeps what an outside source said about a place (a Michelin star, a World's 50 Best rank) as a
  sibling record, in the source's own terms, and never lets it become the place's own data. List entries take the
  same posture.
- **The extraction engine** (ADR-0004) already turns a page into records with a model as its last rung, and
  `MapPlacesKit` (M4 S1) already searches Apple Maps.

## Decision

1. **A place list is a published list we follow.** It has a title, a publisher, its page URL and when it was last
   imported. It's household data like a place: Wendy sees and scores it too (ADR-0002). A list's page URL
   identifies it, so importing the same page again updates that list rather than adding a second.
2. **Every entry is a place.** Importing links each entry to the existing place with the same Apple Maps identity,
   or adds a new place. A new place starts as **to try, someday**, so a hundred imports sit below Jon and Wendy's own
   high and normal picks instead of burying them. They can raise any of them. A place can be on several lists.
3. **The check mark is the place's standing.** An entry counts as **been** when its place is tried, with any verdict
   or none. There's no check column on the entry, so a list and the map can never disagree, and a place on two
   lists is checked on both at once.
   - **Checking an entry** does what Log visit does on a to-try place (ADR-0007 D3): the place becomes tried, and the
     verdict sheet follows, which can be skipped. A visit is optional, as "we've been, a while ago" is.
   - **Unchecking** is a standing change in the place's detail, never a separate list action.
   - **Not for us** isn't been. It's shown on the entry and counted on its own.
4. **The score is ours, and it's computed.** "**31 of 100** · 6 our places · 2 not for us" is worked out from the
   current entries and their places' standings. It's never stored, so it can't drift.
5. **Lists change, and re-importing shows how.** A re-import of a list's page compares what it reads with the
   current entries:
   - A new entry goes through the same review as a first import, and records the day it was first seen.
   - An entry that's gone gets the day it **left**. It moves to *Formerly on the list* and stops counting toward the
     score. Its place is untouched.
   - An entry that comes back loses its left day.
   - Ranks and what the list says are updated to the latest reading.
6. **Importing happens in the in-app browser, from Jon's own session.** **Import as list** is an explicit action
   in the Capture tab, never passive capture. Reading a subscription page that Jon is logged in to isn't working
   around a paywall: the browser shows him what his subscription allows, and the app never sees his credentials
   (ADR-0005 D2). Nothing automated ever fetches a list. The Mac doesn't check them.
7. **Reading the page follows ADR-0004's ladder.** A schema.org `ItemList` on the page comes first. If there isn't
   one, the model reads the page's text with a list-entry schema, in chunks small enough to stay under its token
   limit. An entry needs a name. Rank, the details line and the blurb are kept when present.
8. **Nothing is written until Jon reviews it.** Matching a printed name to an Apple Maps place is where meaning can
   be lost quietly (jon-platform `semantic-fidelity.md`), so this boundary is **review-dependent**. The review lists
   every entry with its rank, the name as printed, the details line, and the place it matched, with an address.
   Uncertain or missing matches are flagged and can be fixed by search. Each row has a **Been** toggle, so the
   first import is also the first round of check marks. **Import** then writes the list, its entries and any new
   places in one transaction.
9. **An entry keeps what the list said, in the list's words.** The name as printed, the details line and the blurb
   live on the entry and are shown there. They aren't copied into the place's own fields: the place's kind comes
   from Apple Maps as for any capture, and a hand edit to the place never touches the entry.
10. **Lists get their own screen.** **Lists** is a sidebar row on iPad and Mac, after Places. On iPhone it's
    in the tab bar beside Places (Jon, 2026-12-24; it first sat under More, as the eighth tab). Places shows which lists a place is
    on ("NYT 100 · #14") and gains an **On a list** filter.

## Considered and rejected

- **A check column per entry.** It could say "been" while the place says "to try". One fact, the standing, answers
  both.
- **Screening entries, keeping only some as places.** Proposed earlier on 2026-11-30, and Jon chose otherwise. A
  score needs every entry to have a place, and "to try, someday" keeps the volume out of the way.
- **A score for each of us.** Jon chose one shared score, and a per-person score would need a per-person standing,
  which ADR-0007 rejected.
- **One list per edition** ("2026", "2027"). The Times' list is updated monthly, not yearly. One list that records
  when entries arrive and leave covers both kinds.
- **Copying the list's cuisine, price or borough into place columns.** That would turn one publisher's words into
  the place's own facts. Galavant ADR-0015 keeps an outside source in its own terms for the same reason.
- **Having the Mac mini fetch lists.** The Times needs Jon's login, and PRODUCT.md rules out logins for automated
  fetching.

## Consequences

- **Two new synced tables, `placeLists` and `placeListEntries`.** Both are permanent once deployed to Production.
  The M5 plan pins their columns.
- **The repo is public,** so no list's text is ever committed. Fixtures are invented lists, as every fixture is.
- **A place's delete also deletes its entries.** A re-import then offers it again as new, so the delete dialog's
  Not for us stays the better choice (ADR-0007 D9).
- **Opening hours and booking windows come in M9**, after pictures, labels, chat staging and lenses. They're what turn a list into "which of these can we eat at this
  stay, and when must we book". They need their own decision, which `open-questions.md` sketches.
- **Galavant could use the same layer.** The shape is recorded in jon-platform's `SEAM-LEDGER.md`, and nothing is
  lifted until a second app wants it.

## Amendment 1 — The rating a list prints (2026-12-06)

**Why.** Jon, 2026-12-06: "when the info is available for free, like on Infatuation, I don't want to lose it.
More info is better." An Infatuation guide shows its score beside each place. The import reads the name, rank,
details, blurb, address and image, and the score has no field of its own. At best the model folds it into the
details line, and the `ItemList` rung drops it.

**Decision (Jon, 2026-12-06).**

1. **An entry keeps the rating as the list prints it,** in a new column, `placeListEntries.ratingAsListed`: "8.4",
   "★★", "4.5/5". It's what the list said, so D9 holds. It's never copied into the place's own fields, and a
   re-import updates it like the rest of the entry (D5).
2. **It comes only from list import.** A critic's review page isn't read for its stars. Jon: a place on the Times'
   100 doesn't need its rating. A separate record of ratings from review pages (Galavant ADR-0015's evaluation) waits
   until ratings that aren't on a list matter.
3. **Every reading rung tries for it.** The `ItemList` rung reads an item's `aggregateRating` or
   `review.reviewRating` when there is one, and the model rung has a `rating` field. A list that prints no rating
   leaves it empty.
4. **It's shown wherever the entry is,** beside the list's name: in the list, on the place's card and detail, and in
   the import review.

**Rejected:** a ratings table of its own now. Every rating Jon wants is on a list, and an entry is already the
record of what a list said.

## Amendment 2 — Ratings the structured data leaves out (2026-12-07)

**Why.** Jon's gate for Amendment 1, 2026-12-07: The Infatuation's Greenpoint guide read through the `ItemList` rung
and kept no ratings. Its schema.org `ItemList` has every place, with address and coordinates, but no rating, and the
scores are printed only in the page's text. Because the `ItemList` rung succeeded, the model never read that text.
`open-questions.md` had predicted the shape: "`ItemList` wins with thinner data".

**Decision (Jon, 2026-12-07).**

1. **When every entry the structured data gives is unrated, one model read of the page's text fills the ratings.** It
   asks only for each entry's rank, name and rating, and a rating joins its entry by rank, else by name. Everything
   else still comes from the structured data, which is the more faithful source for names and places. One rated
   entry means the structured data carries ratings, and the text isn't read.
2. **The read is a bonus, never a requirement.** With no model, or a failed read, the import goes ahead unrated and
   says so in a warning.
3. **The review says where the ratings came from:** "Read from the page's structured data, ratings from its text".
4. **The `ItemList` rung keeps what the structured data already gives,** each item's address and coordinates, and
   matching uses them. The coordinates are evidence for matching, never stored: a matched place keeps Apple Maps'.

**Rejected:** reading the site's own embedded data, where The Infatuation also keeps its scores. That's a per-site
adapter, and ADR-0004's test for one isn't met. The scores are printed on the page, so the model reads them as a
person would. Also rejected: dropping to the model rung for the whole list when
ratings are missing, which would trade the structured data's names and coordinates for a reading of the text.

## Amendment 3 — Correcting a rating, and ratings printed as icons (2026-12-14)

**Why.** Jon, 2026-12-14, importing the Michelin Guide's New York starred list: "many 1 star restaurants come across as
not rated. At very least I need to be able to edit the rating." The page has no structured data, so the model rung
reads its text. Michelin prints stars only as images: one `<img>` per star, the same star icon each time, with
`alt=""`. The text the model gets says `Image URL: …/michelin-star_8519-….svg Alt:` once for a one-star, among about
ten other icons per card (bookmark, "been there", clipboard). It's easy to read past one, and nothing says it's a star
except the file name. There's also no way to fix a misread. A re-import replaces an entry's rating with whatever it
reads, even nothing (D5).

**Decision (Jon asked for the edit, 2026-12-14).**

1. **Jon can edit an entry's rating.** A list's row has **Edit Rating…**, a text field holding the stored rating.
   Saving a blank clears it. It's still the list's rating in the list's terms (D9), set by hand because the
   reading got it wrong, and it's never copied to the place.
2. **A re-import that reads no rating for an entry keeps the stored one.** A rating it does read replaces it, so a
   Michelin promotion from ★ to ★★ still lands. This replaces D5's "updated to the latest reading" for the rating
   only. The cost: a list that stops printing ratings keeps its old ones. Ratings are what Jon wants, so that's
   accepted.
3. **Icon images are named and counted before the model reads the page** (ADR-0004: deterministic first). An image
   with no alt text gets a name from its file name. A run of the same image, back to back, is written once with its
   count. The model then sees "michelin star, 2 times" in place of two bare URLs. The model's instructions say a rating
   shown as repeated star icons is written as one ★ per icon, and that an icon that isn't a score isn't a rating. One
   example is Michelin's green star, for sustainability. Nothing in this is specific to Michelin.

**Rejected:**

- **A Michelin adapter** that reads the cards' `data-distinction` attributes. That would be exact, but ADR-0004's test
  for a per-site adapter isn't met by one list. Named and counted icons fix the reading for any site that prints its
  rating as images.
- **A column marking a rating as hand-set** so that no re-import could overwrite it. D2's rule covers the misread
  case without a schema change. When a reading disagrees with a hand edit, the newer reading is the list's own word.

## Amendment 4 — A list on several pages (2026-12-15)

**Why.** The Michelin Guide's New York starred list holds 71 restaurants across two pages, `…/all-starred` and
`…/all-starred/page/2`. Jon, 2026-12-15: "I fear that will come in as two separate lists. Can I 'add' to a list?" D1
makes a page URL the list's identity, so the second page becomes a second list with its own score. Making both pages
one URL wouldn't help, because D5 would then treat every entry missing from a page as gone: re-importing page 2 would
move all of page 1 to *Formerly on the list*.

**Decision (Jon chose Add page, 2026-12-15).**

1. **A list can have several pages.** In the Capture tab, **Add page to list…** reads the current page and adds it to
   a published list Jon picks. The review is the same as an import's (D8), headed with the list it's adding to.
   Crowd lists aren't offered: a thread is one page.
2. **An entry remembers the page it was read from,** in a new column, `placeListEntries.pageURL`. It holds the page's
   canonical URL, and nil means the list's own page, so every existing entry is already correct. An entry that turns
   up on another page moves to it, since a list's entries shift between pages as it changes.
3. **Any of a list's pages identifies it.** On a page that's already one of a list's pages, Capture offers **Update
   list**, as it does on the list's own page now. D1 still holds for the first page.
4. **Re-importing a page retires only that page's entries.** D5 applies page by page: an entry counts as missing only
   when it was on the page being read. The score, the check marks and *Formerly on the list* cover the whole list,
   as before.
5. **A page that's already its own list can't be added.** Jon deletes that list first. Its places and their standings
   stay, so nothing he checked is lost.

**Rejected:**

- **Following a "next page" link automatically.** Pages are numbered differently on each site, and it would mean
  reading pages Jon hasn't opened. Lists that span pages are rare, and adding one page by hand takes a minute.
- **Merging two lists after the fact** (**Merge into…**). Jon chose Add page alone. A page imported as its own list
  is deleted and added again.
- **A `placeListPages` table.** The page is a fact about each entry, and a page with no entries has nothing to
  reconcile. One nullable column covers it.
- **Adding entries without ever marking any as left,** as a crowd list does. That would give up D5 for every
  multi-page list.

## Amendment 5 — Putting a place on a list by hand (proposed 2026-12-15)

**Why.** Jon, 2026-12-15: "The Michelin scrape missed a restaurant (Four Horsemen, the first restaurant on page 2)…
I need to be able to say 'This restaurant is on this list' and copy over commentary and award level." The reading
can miss an entry, and re-importing may miss it again. An entry is written only by an import (D8), and Amendment 3
lets Jon fix only its rating. So a missed restaurant can't be added, and a misread blurb or rank can't be fixed. The
award (the stars) and the commentary (the blurb) are both on the entry already, so no new field is needed. For a
restaurant that's on the list under a duplicate place, ADR-0007 Amendment 1's merge moves the entry instead.

**Decision (Jon, 2026-12-15).**

1. **Add to list…** puts a place on a published list. It's offered from the place's detail, in its Lists section,
   and from a list's screen with **Add a place…**, which picks one of our places or finds one in Apple Maps. A new
   Apple Maps place starts as **to try, someday**, as an import's does (D2). Crowd lists aren't offered, since their
   entries are counts of mentions in a thread.
2. **Jon fills in what the list says,** in the list's terms (D9): the name as listed (prefilled with the place's
   name), the rank, the rating, the details line and the blurb. On a list with several pages (Amendment 4) he picks
   the entry's page. Only the name is required.
3. **Edit Entry…** opens the same form for any entry, on a list's row, and replaces Amendment 3's **Edit Rating…**.
   Blank fields are cleared, as a blank rating is.
4. **A hand-added entry is an ordinary entry.** It has the same row, score and check mark, and the same
   re-import rules (D5, Amendment 3 D2, Amendment 4 D4). A re-import finds it by the name as listed. That's why the
   form says to type the name as the list prints it. If a re-import of its page doesn't read it, it's marked left
   like any other entry, and the review lists it as leaving.
5. **A place already on the list** can't be added again. If its entry has left, adding it brings the entry back
   with the new fields.

**Rejected:**

- **A column marking an entry as hand-added** so that no re-import could retire it. A list that drops a restaurant
  should still say so, and the review shows each entry that's leaving before anything is written. Amendment 3 turned
  down the same kind of column for ratings.
- **Copying a blurb or rating from another entry.** The only case Jon has is a duplicate place, and ADR-0007
  Amendment 1 moves the whole entry.


## Amendment 6 — On several lists (proposed 2026-12-19)

**Why.** Jon, 2026-12-02: "a grand tally across lists", places on more than one list, ordered by how many lists name
them, then by where they sit on each. It waited for a second list. Four are in now: the Times' 100, the Michelin
Guide's New York stars (two pages), an Infatuation guide, and the r/FoodNYC crowd list (ADR-0014 Amendment 4). A place
on three of them is a stronger pick than one at #14 on a single list, and nothing shows it today. A place's row in
Places names every list it's on, one place at a time.

**Decision.**

1. **On several lists** is a projection over the current entries, as the score is (D4). Nothing is stored and there's
   no schema change. A place counts when it's on two or more lists. Entries that have left (D5) don't count, and a
   list's duplicates through sync count once (`PlaceListSurvivors`).
2. **Its order:** the most lists first. Within the same count, a place ranked on at least one list comes before a
   place on unranked lists only, and those ranked go by the mean of their ranks as a share of each list's length.
   #5 of 38 (0.13) comes before #14 of 100 (0.14). A crowd list (`coverage` set) and an unranked entry count as one
   list and add no share. Then by name, in the app's filing order.
3. **A list's length** is the larger of its current entry count and its highest current rank. The Times' 100 holds
   63 entries today, so #95 is 0.95 of 100, not 1.5 of 63.
4. **It's the first card in the Lists gallery,** shown when at least one place counts. It has the score ring and
   "On several lists", with the place count and the score as a list card has them. Tapping it opens the same
   screen a list opens, with the same score line, Not yet and Open filters, and map mode, and no list actions.
   Each row says where the place stands: "On 3 lists: NYT 100 · #14, Michelin · ★, FoodNYC · 6×", in lists'
   order, with the badge text Places already uses.
5. **The chat sees it.** `find_places` returns each place's position in it, as ADR-0014 Amendment 1 D2 said it
   would once the tally existed.

**Rejected:**

- **A tally card per pair of lists** ("on both the Times and Michelin"). On a list is already a filter in Places,
  and two lists' overlap is the tally with one more filter. Revisit if Jon asks for it.
- **Weighting lists**, so the Times counts more than a Reddit thread. Each list is one vote until a real ordering
  says otherwise.
- **Counting crowd mentions in the share**, so 9× ranks above 2×. A thread's counts aren't a ranking against a
  published list's, and mixing them would make the order hard to read.

**Consequence.** A list's next edition at its own URL (see `open-questions.md`) would count a place twice, once on
each edition. **Retire list** is the fix there, when that edition lands.

## Amendment 7 — Our name on the row, and a star to tap (proposed 2026-12-30)

**Why.** Jon, 2026-12-30: the Michelin list's Arthur was matched to the wrong place, so Jon joined it to ours with Same place as…, and the
row still read "arthur", the way Michelin prints it: "That lowercase is displayed and I can't edit." D9 shows the name as
printed. The printed name can be edited (Amendment 5), but the next re-import writes it back. Arthur had also just won a star that the reading
missed: "I don't know how to type it to add it."

**Decision.**

1. **A list's row shows the place's name.** Once an entry is a place (D2), it's the same place on every list, on the map and in Places, so
   it has one name, and editing the place changes it everywhere. This replaces D9 for the name only. The details line, the
   rating and the blurb are still shown in the list's words.
2. **"Listed as …" shows when the two names really differ,** beyond case, accents, punctuation, a leading "The", or extra words on one
   side. That keeps a wrong match visible, which is how Jon caught this one.
3. **The printed name is still stored, and is still how a re-import finds the entry** (Amendment 5 D4).
4. **★, ★★ and ★★★ are buttons in the entry's form,** on a list that rates in stars or has no ratings yet. The rating is still text in the
   list's terms, so this changes how it's entered, not what's stored.
5. **Edit Entry… also opens from the place's Lists section,** since that's where a missing star gets noticed.

**Rejected:**

- **Rewriting the printed name when places are joined.** The re-import would undo it, and matching depends on it.
- **Showing both names on every row.** Most differ only by case or a neighborhood, so the line would be noise.
- **A stars field with a number.** Lists rate in their own terms: 8.4, 4.5/5, ★★.

## Amendment 8 — The publisher's icon (proposed 2026-12-30)

**Why.** Jon, 2026-12-30, on the Lists page: "Include a header logo from the scraped list". Two of the ten lists there are titled "Greenpoint Best Restaurants",
and only small gray text says which is Eater's. A mark is quicker to find than a name.

What the pages offer, checked that day: The Infatuation, Eater and Michelin name a square touch icon (180, 180 and 60 px), and Reddit a 64 px site icon. Michelin's header logo is
an SVG, and no header logo was found in the other pages' HTML. The Times refused the check, so its icon is unknown until its page is opened in Capture.

**Decision.**

1. **A list keeps its publisher's icon,** the site icon its page names, in a new nullable column, `placeLists.publisherIcon`. It's stored and synced, as pictures are (ADR-0012), so
   Wendy sees it without having opened the page.
2. **It comes only from a page Jon has opened** in the in-app browser, at import or when a list with no icon has its page opened again. It's one or two small requests for what a browser
   loads with that page. D6 still holds: nothing automated fetches a list.
3. **One icon serves every list from the same site.** A subreddit's list has Reddit's icon, and its name says which subreddit.
4. **Finding it is deterministic.** The page's `<link>` tags name it, and no model is asked.

**Rejected:**

- **The header's wide logo.** It's the more recognizable mark, but it's usually an SVG, which ImageIO can't read, or it isn't in the HTML. Photographing it out of the web view would need a rule for
  each site, and a wide logo has a different width on every card.
- **Shipping the logos in the app.** The repo is public, and each new publisher would need a build.
- **An icon service,** such as Google's favicon address. It would tell a third party which sites Jon reads.
- **A publishers table.** One small image on each list is simpler than a second synced record to keep joined.
