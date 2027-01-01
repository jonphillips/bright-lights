# ADR-0026: The look — a booked night is lit

*Status: proposed — 2026-12-31. Summary: Bright Lights takes its look from its icon, a lit marquee under a night sky.
Night blue is the accent. Amber means booked and nothing else. One card on the trip carries the identity, and
everything else is system lists, system type and system materials. Warnings stop being orange. No schema change.*

## Context

Jon, 2026-12-31, with screenshots of six screens: he wants things "to step up a notch, be more elegant, but still look
like an iOS app and not a website." He agreed to the direction below the same day, from mockups.

The app has no theme. Everything is the default accent blue on `.quaternary` gray, so nothing on screen says which
app it is, and three problems follow:

- **Blue does every job:** selection, links, counts, calendar marks and buttons.
- **Orange does several:** a cancelled show, a source that's due, a list entry with no match. In Capture nearly every
  row is orange, so it says nothing.
- **Empty and full look alike.** All Visits draws every day as the same gray box, so a week with four dinners has the
  same shape as an empty one.

jon-platform `ui-and-platforms.md` § Visual craft asks for a foundation before any screen is polished, and leaves an app's
values to the app.

## Decision

1. **A booked night is lit.** A day with something booked in the evening is drawn in the marquee's amber, wherever a
   stay's days are drawn. An open night isn't. [ADR-0008 Amendment 6](0008-the-stay-plan.md#amendment-6--nights-and-one-color-of-pin-proposed-2026-12-31)
   says what counts.
2. **Amber means booked, only.** Nothing else is amber or orange: no warning, no badge, no decoration. The words are always
   there too, so color is never the only sign.
3. **Night blue is the accent,** from the icon's sky. It's the asset catalog's `AccentColor`, so every
   `Color.accentColor`, tint and system selection follows it with no edits.
4. **A warning is words and a symbol.** `exclamationmark.circle` before the text. A note to read (No longer listed, Due) is
   secondary. One that asks for something (Choose a match) is primary. Red stays for deleting.
5. **One showpiece.** The trip's card is a night sky with the stay's days as lit or unlit tiles. No other screen gets a
   gradient, a glow or a picture of the sky.
6. **Everything else is the system's.** SF at the text styles, so Dynamic Type works; inset grouped lists; system bars, menus and
   glass. No custom font, no custom bar, no card that isn't a list section.
7. **A row reads the same way everywhere:** when (a time, or a date tile), then the name, then one line of detail, then at most
   one status glyph. The name is a name, never a sentence.
8. **A list goes left of its map,** on every screen that has both, as Places does.

### Values

| Name | Light | Dark | Used for |
| --- | --- | --- | --- |
| `AccentColor` | `#24377F` | `#6480EE` | the accent |
| `Lit` | `#FFE6B8` | `#F0B252` | a lit day's fill, on a list's background |
| `OnLit` | `#3A2203` | `#2A1700` | text on `Lit` |
| `Bulb` | `#C77700` | `#FFC265` | the booked glyph |
| `Night` | `#24377F` | `#24377F` | map pins; white text on it in both appearances |

The trip's card looks the same in both appearances: a top-to-bottom gradient from `#00123D` to `#0A3380`; a radial glow of
`#FF8C33` at 75%, centered just outside the bottom leading corner and gone by 210 pt; lit tiles from `#FFDE99` to `#FFB854`
with text `#331C00`; unlit tiles white at 12% with white text.

Contrast: white on the accent is 10.9 in light. In dark the accent is 4.75 on a list row and white on it is 3.6, about what system
blue gives. Text on `Lit` is above 9 in both. `Bulb` is above 3, enough for a glyph, so text is never drawn in it.

## Considered and rejected

- **Amber as the accent.** It reads poorly as text on white, and it would make every button look booked.
- **Marquee red as the accent.** It looks like Delete.
- **A serif display face,** the house default for titles. The marquee isn't a page, and Jon asked for iOS, not a website.
- **Dark only.** It suits the name, but the iPad is used for planning by day. Both appearances work.
- **A shared theme package.** Two apps now have themes, Cockpit's and this one, and they share no values or components. The
  house rule is to extract on the second need for the same thing, and there isn't one yet.

## Consequences

- The app gets its first asset catalog and a small `Theme` file. Views name `Theme` colors, never hex.
- `DayPalette` goes (ADR-0008 Amendment 6).
- The mockups in [`docs/mockups/M15`](../milestones/archive/M15-booked-nights-are-lit.md#the-mockups) are the spec for look. Where one
  disagrees with a brief, the brief wins.
