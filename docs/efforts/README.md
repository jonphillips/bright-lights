# Efforts

Briefs for work outside a milestone's slices (jon-platform ADR-0005 D4), handed to the executor through
[NEXT_UP.md](../NEXT_UP.md). A brief is a dispatch document: the reasons live in the ADR it implements.

**The root holds only live briefs** (ADR-0005 D10). A live brief's header opens with `Status:` **Designed**,
**Ready**, **Dispatched** or **Blocked**, then a one-line `Summary:`. Finished briefs move to [archive/](archive/)
with `jon-platform/scripts/archive-brief`. **The table's row order is the queue** (D12).

| Brief | Implements | Status |
| --- | --- | --- |
| [faster-ui-tests](faster-ui-tests.md) | [verification.md](../verification.md) line 2 | Ready |
| [calendar-pickers](calendar-pickers.md) | bug fix (Settings → Calendar pickers) | Ready |
| [calendar-reservations](calendar-reservations.md) | [ADR-0019](../decisions/0019-the-calendar-and-stays.md) Amendment 2 | Ready |
