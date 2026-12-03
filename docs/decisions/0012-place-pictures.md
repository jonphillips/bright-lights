# ADR-0012: Place pictures — Galavant's image tiers, from the list, the website, a chat or Photos

*Status: proposed — 2026-11-30, amended 2026-12-03 (Amendment 1). Summary: A place can have pictures, stored the way Galavant stores an idea's
(Galavant ADR-0009): a display copy of about 300 KB and a thumbnail, both synced inline in their own table. A picture
comes from a list entry's photo, the place's own website, a chat that staged the place, or Photos. The processing
code is lifted from Galavant into jon-platform, never copied. Pictures make places, lists and lenses something to
browse.*

## Context

Jon asked on 2026-11-30 for places to have images "in the same way that they do on Galavant", scraped from the
source. Galavant settled how in ADR-0009:

- **CloudKit only**, with no server and no S3.
- **Processing is pure** (bytes in, a display image and a thumbnail out), and kept apart from storage.
- **A dedicated image table** with one foreign key to its owner, so place rows stay light.
- **A display tier** of about 1,600 px and 300 KB, plus a thumbnail, both stored inline. A full-resolution
  `CKAsset` was deferred and hasn't been needed.

Galavant's `GalavantImaging/ImageProcessing.swift` does the processing and imports only Foundation, CoreGraphics,
ImageIO and UniformTypeIdentifiers. Its page-image extraction lives in `GalavantCapture` and depends on SwiftSoup
and Galavant's parse builder.

The Times' list shows a photo with every entry (ADR-0011's context), and most restaurant websites name a preview
image in their page's metadata.

## Decision

1. **A place has up to four pictures,** in a `placeImages` table that's a child of `places`. Each row holds the
   display copy and the thumbnail as inline data, their size, where the picture came from, and its order. The
   first is the place's **cover**. Galavant ADR-0009's tiers and limits apply unchanged: about 1,600 px and 300 KB
   for display, 320 px for the thumbnail, and no full-resolution copy.
2. **Processing is lifted into a jon-platform package, `ImagingKit`,** from `GalavantImaging`. It stays pure and
   domain-free. Galavant keeps its copy until it adopts the kit in a Galavant dispatch, as with `MapPlacesKit`.
   Galavant's SwiftSoup page-image pipeline isn't lifted. Bright Lights needs only a page's preview image (below).
3. **Where pictures come from:**
   - **A list entry's photo,** read at import (ADR-0011). It's added to a place with no pictures, for entries new
     to the list. A list's **Add list photos** does the same for every entry whose place has none, which is how
     lists imported before pictures existed get theirs.
   - **The place's website.** When a place with a website is added, and on **Find a picture**, Bright Lights
     fetches the place's website page once and reads its preview image: `og:image`, then `twitter:image`, then a
     JSON-LD `image`. *Amended 2026-12-02 (M6 S2a):* the page is the place's stored `websiteURL`, not the site's
     root, since Apple Maps gives a branch its own page. It follows ADR-0003 D4's manners: robots.txt honored, no logins, and one page per request.
   - **A chat** that stages a place with an image link (ADR-0014).
   - **Photos,** from the picker on the place's detail.

   Every picture goes through the same path: bytes, then `ImagingKit`, then the table (Galavant ADR-0009 D6).
4. **A picture records its source,** as a kind (`list`, `website`, `chat`, `photos`) and the URL it came from. The
   detail shows it in small type under the picture.
5. **Pictures are shown** in the place's detail header, as a thumbnail in check-sheet and list rows, and on lens
   cards (ADR-0015). *Amended 2026-12-02 (M6 S2a):* the map's callout is dropped. The map has no callout, and
   tapping a pin opens the detail, which shows the picture. A place with no picture shows its kind's symbol, as today.
6. **Hand choices win.** Jon or Wendy can choose the cover, reorder, remove a picture, or add one from Photos. A
   removed picture isn't fetched again automatically for that place. **Find a picture** is the explicit way back.

## Considered and rejected

- **Storing image URLs and loading them on demand.** Galavant ADR-0009 rejected it for good reason. Links rot, a
  paywalled CDN may refuse them, and the map and lists would need the network to look right.
- **Apple Maps' Look Around as the default picture.** It's a street view, not the place, and it needs a network
  call every time it's shown. It may suit places with nothing else, later.
- **A full-resolution tier.** Galavant hasn't needed one, and Bright Lights' pictures are for recognizing a place.

## Consequences

- **A new synced table, `placeImages`,** permanent once in Production. About 100 list places is roughly 30 MB in
  Jon's iCloud, shared with Wendy.
- **The repo is public,** so no real picture is ever committed. Test images are generated.
- **A seam lift:** `ImagingKit` moves into jon-platform with a `SEAM-LEDGER.md` row and an `EXTRACTION-NOTES.md`
  row, and Galavant's adoption is recorded as owed.
- M6 builds it, after M5.

## Amendment 1 — the website's pictures, Galavant's way (proposed 2026-12-03)

S2a read only a page's preview image, and on restaurant sites that's often the logo. Jon's first device check on
2026-12-03 got a logo, and no choice. Galavant had already found this: its `BodyImageExtractor` notes that "a page's
`og:image` is often just a logo, while the good photographs are gallery / CSS-background images." D2's last two
sentences were the wrong call. Jon expected Galavant's behavior, and on 2026-12-03 he chose it: "Get the 4 pictures
and I can choose one."

1. **Galavant's page-image pipeline is lifted into a jon-platform package, `PageImagesKit`.** It holds the candidate
   harvest (structured data, meta tags, microdata, then the page body's images, lazy-loaded, responsive, CSS
   backgrounds and `<noscript>` fallbacks), the URL hygiene filter that drops logos, icons and sprites, the size
   floor, and the on-device Vision ranking that sinks utility images. Galavant keeps its copy until it adopts the
   kit, as with `ImagingKit`. This replaces D2's "Galavant's SwiftSoup page-image pipeline isn't lifted."
2. **A website fetch keeps up to four pictures,** the place's limit, best first. The cover is Vision's pick, and
   Jon or Wendy choose another by tapping it (D6). This replaces D3's website bullet: one page request, as
   before, then the page's candidate images, one at a time, at most eight per fetch. The page's own images are
   what a browser loads with it, so their hosts' `robots.txt` isn't read.
3. **Find a picture fills the room left** from the same pipeline, skipping images the place already has. A removed
   picture can come back this way, which is D6's explicit way back.

No schema change. Pictures already fetched stay until they're removed by hand.
