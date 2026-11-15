# Rewrite design folder

Start here in a new session. The Python app in this repo is the first
build; the rewrite does not port its code. Read in order:

1. LESSONS.md: what the first build taught (the part worth carrying over).
2. The feature list (Aryan, being written; frozen by about 2026-11-22).
3. COORDINATOR.md: agent work queue, leases, roaming runners, loop limits.

## How decisions are made

Each open decision has an id (D1, D2, ...), options, a current lean, and
the test that settles it. A decision is committed only after its test has
run or a written reason says why no test is needed. Record the outcome in
the doc that owns it, with the date and the measurement.
