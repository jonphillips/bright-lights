# Effort — Correct a list entry's rating, and read ratings printed as icons

**Status:** Ready · **Summary:** A list's row gets **Edit Rating…**, so Jon can fix a rating the import misread. A
re-import that reads no rating keeps the stored one. The page text the model reads names each icon image that has no
alt text, using its file name, and counts back-to-back repeats, so Michelin's star icons read as "michelin star,
2 times" and land as ★★. No schema change.

**Implements:** [ADR-0011 Amendment 3](../../decisions/0011-place-lists.md#amendment-3--correcting-a-rating-and-ratings-printed-as-icons-2026-12-14).
**Model:** `ListExtraction.paragraphs` / `replacingImages` and the model rung's system prompt (`ListExtraction.swift`),
`ListRatingsTextExtractor`'s prompt, `PlaceList.makeEntry` (`PlaceList.swift`), `ListsModel.Destination`
(`ListsModel.swift`), `PlaceListDetailView` (`BrightLights/ListsView.swift`).

## Why

Jon imported the Michelin Guide's New York starred list on 2026-12-14, and many one-star restaurants came in unrated.
The page has no schema.org `ItemList`, so the model rung reads it. Each card prints its stars as images: one
`<img src="…/michelin-star_8519-e01f8a46….svg" class="michelin-award" alt="">` per star, back to back, among about ten
other icon images (bookmark, clipboard, "been there"). `replacingImages` turns each image into
`Image URL: <src> Alt: <alt>`, so a one-star card reads as a single bare URL with an empty alt. Nothing tells the model
it's a rating, and a count of two or three is left to the model to work out. There's also no way to fix a misread.

## The work

1. **Name and count icon images** in `replacingImages`, used by every list text read:
   - **Name.** When an image's `alt` is empty or missing, derive a name from its `src`. Take the last path component
     without the query or fragment, then drop the extension. Split it on `-`, `_`, `.` and spaces. Drop tokens that are
     all digits, and tokens of 8 or more hex characters. Join the rest with spaces, lowercased. So
     `michelin-star_8519-e01f8a46cd78113499b826a74e01e7ac.svg` gives `michelin star`. If nothing is left, there's no
     name.
   - **Count.** Consecutive `<img>` tags with the same `src`, separated only by whitespace, become one marker.
   - **Marker:** ` Image URL: <src> Alt: <alt> ` as today. Append ` Name: <name>` when the alt is empty and a name was
     derived. Append ` Count: <n>` when n > 1. For example: ` Image URL: https://…/michelin-star_8519-….svg Alt: Name:
     michelin star Count: 2 `.
2. **Tell both readers what a counted icon means.** Add this to the model rung's system prompt in `ListExtraction` and
   to `ListRatingsTextExtractor`'s: "A rating can be printed as repeated icon images, shown as an Image with a Name
   and a Count. When the name is a star, the rating is that many ★ characters, ★ for one image. An icon that isn't a
   score isn't a rating. That includes a green or sustainability star, a bookmark and a heart."
3. **A re-import that reads no rating keeps the stored one.** In `PlaceList.makeEntry`, `ratingAsListed` is the
   incoming rating when it's non-blank after trimming. Otherwise it's `existing?.ratingAsListed`. This applies to
   every list kind. `ratedCount` still counts only incoming ratings.
4. **Edit Rating…** on a list's entry:
   - Add `PlaceList.setRating(_ rating: String?, entryID: UUID, now: Date, in db: Database)`. It trims the value,
     stores blank as `nil`, and sets `updatedAt`.
   - Add `Destination.editRating(PlaceListEntry)` to `ListsModel` and a model method that saves through the
     database dependency. A failure shows the existing `.error`.
   - In `PlaceListDetailView`, the row's `.contextMenu` gains **Edit Rating…** after **Log visit**, for rows with an
     entry. It presents an alert titled "Rating", with a text field holding the current rating (placeholder "★, 8.4,
     4.5/5"), **Save** and **Cancel**. The row and the place's card pick the change up from their observed queries.
   - Rows under *Formerly on the list* don't get it.

## Tests (package)

- `paragraphs` on an invented fixture (a "Lantern Guide" page whose cards print `lantern-star_1234-0a1b2c3d4e5f.svg`
  icons with `alt=""`, one, two and three per card):
  - each card's text has the right `Name: lantern star` and `Count:`, and a single icon has no `Count:`;
  - an image with real alt text is unchanged;
  - two identical images separated by text aren't merged.
- The name rule on its own: hash and digit tokens dropped; a file name that's all hash gives no name.
- `importList`: re-importing an entry with no rating keeps a stored "★". Re-importing with "★★" replaces it.
- `setRating`: stores the trimmed value, and blank clears it.
- `ListsModel`: `editRating` saves and dismisses, and a database failure shows `.error`.

## Not in this effort

- **The guide's second page.** Michelin's New York starred guide holds 71 restaurants across two pages
  (`…/all-starred` and `…/all-starred/page/2`). The first page has 48: 38 one-star, 8 two-star and 2 three-star.
  Importing reads one page, and each page URL is its own list. Following pages is a separate decision. Jon raises it
  if he wants it.
- Editing the rating in the import review. Edit it after importing. Item 3 keeps the edit through later re-imports.

## Done when

`scripts/check-drift.sh` passes; closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

TestFlight, iPad.

1. Lists → Michelin → long-press a one-star row that shows no rating → **Edit Rating…** → type ★ → **Save**. The row
   reads "· ★", and so does the place's card.
2. Open the list's page and re-import it. In the review, the one-star, two-star and three-star rows read ★, ★★ and
   ★★★, and none that show stars on the page are blank.
3. Import. The rating you set by hand is still there.
