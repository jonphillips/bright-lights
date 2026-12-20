# Next Up — While we're here shows the next stay

**Slices:** effort `next-stay`
**Briefs:** [docs/efforts/next-stay.md](efforts/next-stay.md)
**Done when:** per the brief

**Paired run.** This brief runs twice, once per Codex model, to compare executors (jon-platform
`docs/efforts/codex-trace.md` § Comparing executors). The architect reviews both PRs and merges one. Jon's
word names the run:

- **"go a":** `start-dispatch --branch effort/next-stay-a`.
- **"go b":** only after run a's PR is open. If this checkout is on `effort/next-stay-a`, `git switch main`
  first (run a is pushed). Then `start-dispatch --branch effort/next-stay-b`. Don't read run a's branch, PR
  or diff.
- **"go" alone:** stop and ask Jon which run.
- No PR, commit or DONE-LOG entry names the model.

**Owed:** see [device-passes.md](device-passes.md)
