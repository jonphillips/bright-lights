# Next Up — M14 · S1: The trip is the plan

**Slices:** M14 · S1
**Briefs:** [docs/milestones/M14-the-trip-and-the-season.md §S1](milestones/M14-the-trip-and-the-season.md#s1--the-trip-is-the-plan), [ADR-0008 Amendment 3](decisions/0008-the-stay-plan.md#amendment-3--the-trip-the-season-and-the-to-do-proposed-2026-12-19)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** While we're here becomes the stay plan for the current or next stay, with the picked listings as options
under each day. No model, no schema change. Every fixture is invented: the repo is public.

**Paired run.** This slice runs twice, once per Codex model, to compare executors (jon-platform
`docs/efforts/codex-trace.md` § Comparing executors). The architect reviews both PRs and merges one. Jon's word
names the run:

- **"go a":** `start-dispatch --branch m14/s1-the-trip-is-the-plan-a`.
- **"go b":** only after run a's PR is open. If this checkout is on run a's branch, `git switch main` first (run a
  is pushed). Then `start-dispatch --branch m14/s1-the-trip-is-the-plan-b`. Don't read run a's branch, PR or diff.
- **"go" alone:** stop and ask Jon which run.
- No PR, commit or DONE-LOG entry names the model.
