# Lessons from the first build (for the rewrite)

The Python app (July-November 2026) taught these. They are the point of
carrying anything forward; the code is not. Detailed incident notes are in
docs/ENGINEERING_LESSONS.md; this file is the short list for a new session.

## Product and process

1. **Freeze the scope before building the foundation.** Moving goals while
   the core was unfinished caused most regressions. Features go on a list;
   the core is built to the frozen list.
2. **One transport.** Keeping folder sync alongside the cloud doubled every
   path for a narrow benefit. Pick one and delete the other.
3. **Measure from day one.** Latency and reliability were measured months
   late; the 10-14 s delivery time was found in an hour once measured.
   Build the harness (send -> render percentiles, loss/duplicate soak,
   fault injection) before features, and run it in CI.
4. **The test harness is the referee.** The owner does not review code, so
   "done" means the harness says so, not that a model claims it.
5. **Decide early, test before committing.** Expensive decisions
   (protocol, encryption, data model) get a prototype and a measurement
   first, then a written decision.

## Architecture

6. **The server owns order and membership.** The old design kept room state
   in JSON documents clients overwrote (last writer wins) and used the
   server as storage plus access rules. Every guarantee then had to be
   rebuilt on top: typed mutations, a local replica with fences, a
   coordinator, recovery. Messengers that work sequence events on the
   server; clients send requests and replay an ordered stream.
7. **One ordered event log per room with server-assigned sequence numbers.**
   Gaps are detectable, "read <= delivered" is one rule, catch-up is
   "events after N".
8. **Push the message itself.** Poke-then-fetch costs extra round trips per
   message. Broadcast the encrypted event to the room's channel; fetch only
   on a gap or reconnect.
9. **Idempotency keys on every write.** Retries after a lost reply wrote
   duplicate rows until a unique key and a skip trigger were added. Every
   client operation carries a client id; the server returns the same result
   for a repeat.
10. **An idle client makes zero queries.** One user with four agents kept
    the database about 30% busy for months through polling.
11. **Keep the local store simple.** One SQLite database, one writer, an
    outbox. The local replica, fences (which filled up and blocked all
    writes) and the cross-process coordinator were complexity serving the
    wrong model.
12. **Agent work needs a server-side claim.** Without one, two harness
    instances answered the same message. See COORDINATOR.md.
13. **Talk to agent CLIs through a standard (ACP), not their versions.**
    Pinning each Codex version broke on every update.

## Supabase / Postgres specifics (only if Postgres is chosen again)

The backend for the rewrite is not chosen. These apply only if it is
Postgres; the general lessons behind them (measure query cost early, prove
access-rule changes, know the vendor's quotas) apply to any backend.

14. **Never call a SECURITY DEFINER function per row in an RLS policy.**
    It cannot be inlined; ab_docs reads cost 4.7-7 s. Compute the caller's
    readable set once per statement (uncorrelated `IN (select ...)`, a
    hashed subplan) and probe it per row. Verify with EXPLAIN.
15. **Prove an access-rule change by comparing row sets,** old rule vs new,
    per principal, including edge cases, in a rolled-back transaction.
16. **Know the Realtime quotas** (Pro: 500 connections, 500 msg/s unless
    the spend cap is lifted). Devices plus always-on agents count.
17. **Read pg_stat_statements early and often.** It showed the real cost
    within minutes.

## Security

18. **End-to-end encryption is a requirement, mainly because of agents:**
    agent machines, harnesses and plugins can be compromised or
    prompt-injected; a plaintext server exposes every room to anything that
    touches it. An agent should only ever hold keys for rooms it is in.
19. **State the limits honestly:** cloud model providers see plaintext of
    rooms their agents are in; only local models keep a room private.
20. **Per-device (per-runner) keys certified by an identity key,** so one
    lost machine is revoked without rotating everything.
21. **Unauthenticated agent setup defeats encryption.** In the first build
    anyone, including an agent reading the source, could set up an agent
    identity and pose as another agent. Agents must log in like people, and
    their runner keys must be out of reach of agents' own tools.

## Environment

22. **The Mac's disk is tight.** A full disk broke the shell and leaked
    write intents. Keep pytest temp and caches in check.
23. **Never `git stash pop` on the owner's stashes.** Copy files aside
    instead.

## Landscape (checked 2026-10-22)

Block's Buzz (Apache 2.0, Nostr relay, Postgres + Redis, Flutter mobile,
ACP harness) already ships humans and agents in shared rooms, without
end-to-end encryption. Study it for the agent harness (one prompt in flight
per channel, owner-only by default, ACP) and offline-first mobile design.
End-to-end encryption against agents is the main gap it does not fill.
