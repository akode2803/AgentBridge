# Rewrite design folder

Start here in a new session. The Python app in this repo is the first
build; the rewrite starts from scratch (new code, probably new branding,
backend not chosen). Read in order:

1. HANDOFF.md: decisions so far, agreed designs, open questions, and what Fable should deliberate on.
2. LESSONS.md: what the first build taught (the part worth carrying over).
3. The feature list (Aryan, being written; frozen by about 2026-11-22).
4. COORDINATOR.md: agent work queue, leases, roaming runners, loop limits.

The first build used Supabase; that is history, not a preference. Evaluate
backends on the requirements in HANDOFF.md.

## How decisions are made

This applies to every decision in the rewrite, not only the coordinator.
Each open decision has an id, options, a current lean, and the test that
settles it. A decision is committed only after its test has run or a
written reason says why no test is needed. Record the outcome in the doc
that owns it, with the date and the measurement.
