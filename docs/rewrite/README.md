# Rewrite design folder

Start here in a new session. The Python app in this repo is the first
build; the rewrite starts from scratch (new code, probably new branding,
backend not chosen).

## Status (2026-11-16, end of day)

The critique and blueprint that HANDOFF.md asked for are written, and
Aryan has answered most of QUESTIONS.md (see its "Answers so far").
BLUEPRINT.md has been reworked for his answers: one message key per
membership period changed daily, a 7-day window kept on the server, the web app in
scope, two harness modes, his sizes. CRITIQUE.md keeps the original
argument plus an "Outcomes" section. Everything technical is still a
proposal until its test has run. The feature list is still being
written (frozen by about 2026-11-22).

**Working arrangement (Aryan, 2026-11-16).** Fable guides; Opus builds
and runs the long tests, because Fable's quota is small. After the
feature list is frozen and the open details are settled, Fable writes
the final set for a fresh workspace: architecture, work plan in natural
stages, hard rules, test guidance, pitfalls, and where to adopt open
source. Until then this folder is the working record. The plan is to
build a solid messaging protocol first, then the rest.

**Backend decided 2026-11-16: Cloudflare** (BACKENDS.md, top). The
documents for the fresh workspace are in `new-workspace/` at the root
of this checkout: that folder is meant to be copied out as the new
repository's first commit. It holds the rules (`CLAUDE.md`), a small working set (`docs/STATUS.md`,
`docs/plan/`) and reference files (`docs/reference/`: architecture,
protocol, testing, decisions, findings), the benchmark log,
plus the first tested code (the reference model of the server and the
client's range bookkeeping). **Copy the folder itself, not a git
checkout of it:** this repository's local exclude list hides any file
named `CLAUDE.md` from git, so a commit made here would leave it out. This folder (`docs/rewrite/`) stays behind as
the record of how the design was reached.

**From 2026-11-17 `new-workspace/` is the source of truth.** Decisions
made after the backend choice (including those in Opus's note of
2026-11-16 on agents, roles, group settings and privacy) are recorded
only there, in `docs/reference/DECISIONS.md` and `ARCHITECTURE.md`.
BLUEPRINT.md and the other files here are the record of how the design
was reached and are not kept current.

Next actions, in order:

1. Nothing is open with Aryan from QUESTIONS.md. The last relay set
   the window to 7 days, agreed the daily key change, allowed several
   logins on one device, and put Windows, macOS and Android first with
   the iPhone last.
2. Aryan: yes or no on A16 (hold messages for people who are away)
   and A17 (copy history between a person's devices) in QUESTIONS.md.
3. Stage P, backends: both prototypes ran (BACKENDS.md, "First
   results" for each and "The two side by side"). Both pass every mark
   tried. Left on both: M5 (idle for a day), M8 (storage limit), M9
   (past a quota, not on the shared Supabase organization), a second
   region; on Cloudflare also M2 in full and whether the Marseille
   routing from India can be improved. Prototypes are still deployed:
   `spikes/rewrite-p/supabase/teardown.sql` and deleting the Worker
   `stagep-server` remove them.
4. Stage P, encryption: M10 on macOS and M14 passed (BLUEPRINT.md,
   "Measurements so far"). Left: M10 on Windows, Android and
   WebAssembly; M11-M13, M15, M37; key theft (T7). Rust is installed
   on this Mac under `~/.cargo` and `~/.rustup` (about 0.5 GB; the
   shell profile was not changed, so use `~/.cargo/bin`).
5. The feature list is checked against QUESTIONS.md A11.

## Read in order

1. HANDOFF.md: the brief, Aryan's decisions of 2026-11-15, the open
   questions. (Not in git; see QUESTIONS.md, last section.)
2. LESSONS.md: what the first build taught.
3. CRITIQUE.md: what is wrong, missing or contradictory in the plan.
4. QUESTIONS.md: what only Aryan can decide.
5. BLUEPRINT.md: how the app works end to end, the decision register,
   the build order.
6. BACKENDS.md: scored comparison, free-plan arithmetic, the prototypes
   that choose.
7. TEST_HARNESS.md: the referee, and every test the other files cite.
8. COORDINATOR.md: the agent work queue. BLUEPRINT.md sections 8.10-8.15
   and CRITIQUE.md C11 propose changes to it.
9. The feature list, when Aryan shares it.

The first build used Supabase; that is history, not a preference.

## How decisions are made

This applies to every decision in the rewrite, not only the coordinator.
Each open decision has an id, options, a current lean, and the test that
settles it. A decision is committed only after its test has run or a
written reason says why no test is needed. Record the outcome in the doc
that owns it, with the date and the measurement.

Two additions from the critique (C1, C16): the pass mark is written
before the test runs; and this folder does not grow a new file per
topic. A decision goes in the file that owns it.
