# Backend shortlist

Written 2026-11-16. Answers HANDOFF.md question 1: scored comparison,
shortlist, and the prototypes that choose.

**Decided by Aryan, 2026-11-16: Cloudflare,** one SQLite-backed Durable
Object per server. His reasons: the limits are generous, he will trade
some round-trip time from India for it, people he asked report the
service as stable, and most of the first build's lag was its own
configuration, not the vendor. If Cloudflare proves unreliable, the
loss is small: the server is thin and the design ports to any single
process with SQLite. The checks still running (latency across the day,
a day idle) are recorded below when they finish; they inform, they no
longer decide. The text from here down is the record of how the choice
was reached. **(Original status line: nothing is chosen.)** The
lean is Cloudflare Workers with one SQLite-backed Durable Object per
server; Supabase is the second prototype. The choice is made by the
measurements M1-M9 below, against pass marks written here in advance.

All limits were read from the vendors' own pages on 2026-11-16 (sources
at the end). Free tiers change; M7 re-reads them before the decision.

## What the server has to be

From HANDOFF.md, restated as ten criteria:

| # | Criterion |
|---|---|
| R1 | A non-engineer sets it up on a free plan; the app finishes through the vendor's API |
| R2 | The app can upgrade it and roll back |
| R3 | Orders each group's events correctly, by construction if possible |
| R4 | Pushes events and streamed agent output at low latency, inside the free quota |
| R5 | Atomic claims for the work queue |
| R6 | Runs our own code on the free plan (signature login, rate limits, rules) |
| R7 | Survives always-on agents: near-zero idle cost, no inactivity pause |
| R8 | Bounded storage it can measure and trim itself |
| R9 | Holds files briefly on the free plan without a payment card |
| R10 | Can be left for another host later |

R6 matters more than HANDOFF.md suggests: with no passwords (CRITIQUE.md
C3) the server logs devices in by signature, so a vendor's built-in
login adds little, and a backend that cannot run custom code for free
cannot enforce the queue or rate limits.

## Free-plan facts

| | Cloudflare Workers + Durable Objects | Supabase | Convex | Firebase (Spark) |
|---|---|---|---|---|
| Server code on free | Yes | Yes (Edge Functions, 500,000 calls/month) | Yes | **No** (Functions need a billing account) |
| Requests | 100,000/day; incoming WebSocket messages count 1 per 20; outgoing free | No request cap; 5 GB egress/month | 1,000,000 function calls/month, **subscription updates count** | Firestore 50,000 reads and 20,000 writes/day |
| Realtime | WebSockets on the object; hibernate at no cost | 200 connections; **2,000,000 messages/month, counted per recipient**; 100 messages/s, disconnects above | Reactive queries only, no broadcast | Realtime DB: 100 connections |
| Storage | 5 GB SQL per account; 100,000 rows written/day, 5,000,000 read/day | 500 MB database, 1 GB files | 0.5 GB database, 1 GB files | 1 GiB; file storage not on Spark |
| Compute | 13,000 GB-s/day of awake object time (128 MB each); CPU 10 ms per Worker request | Not stated on the pages read | 20 GB-hours actions/month | n/a |
| Pause when idle | No | **After 1 week of inactivity** | Not stated | No |
| Backups on free | 30-day point-in-time restore exists; availability on free not stated | None | Not stated | None |
| Setup by API | **Sign-in (OAuth) for third-party apps since June 2026,** with PKCE for mobile and desktop apps and scopes named like API permissions; then upload script and bindings by REST | **Sign-in (OAuth) integration:** create project, run SQL, deploy functions, set secrets | Management API **not on Free or Starter**; code deploys through a Node command-line tool | Possible but needs a broad Google Cloud permission |
| Over the limit | That kind of operation **fails until 00:00 UTC** | Notice and grace period; per-second limits disconnect | Writes may fail | Fails until daily reset |

## Scores

0 = cannot, 1 = poor, 2 = workable, 3 = good. Reasons below the table.

| | R1 | R2 | R3 | R4 | R5 | R6 | R7 | R8 | R9 | R10 | Total |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Cloudflare, one object per server | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 2 | 2 | 1 | **26** |
| Supabase | 3 | 2 | 2 | 1 | 3 | 2 | 1 | 2 | 3 | 2 | **21** |
| Convex | 1 | 1 | 3 | 1 | 3 | 3 | 2 | 2 | 2 | 1 | 19 |
| PocketBase on a free VM | 0 | 1 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | out (R1) |
| Firebase | 1 | 1 | 1 | 1 | 1 | 0 | 2 | 1 | 0 | 1 | out (R6) |
| Matrix homeserver | 0 | 1 | 1 | 2 | 0 | 1 | 2 | 1 | 2 | 3 | out (R1) |
| Nostr relay | 0 | 1 | 0 | 2 | 0 | 0 | 2 | 1 | 1 | 3 | out (R1, R3) |

**Cloudflare.** A Durable Object is a single-threaded unit with its own
SQLite database and WebSockets. One per server gives a total order of
events, atomic claims and fan-out to sockets with no coordination at
all (R3, R5): the class of race the first build fought cannot occur.
Sockets hibernate, so idle runners cost nothing (R7). Upgrades are a
script upload with version rollback (R2). Weak points: setup has a sign-in flow, but only since June 2026, and our app must
first be registered with Cloudflare and its domain verified (R1; an
earlier version of this file wrongly said a token had to be pasted); daily limits are hard walls, so the server must
meter itself (R8); file storage in its object store asks for a payment
card, so files would go into SQLite in chunks (R9); the object API is
Cloudflare's own (R10), though "one process, one SQLite file" runs
anywhere.

**Supabase.** The best setup story (R1): a real sign-in flow and an API
for everything. Postgres does claims well (R5). Weak points: Realtime's
quota is counted per recipient and streaming multiplies it (R4, sums
below); the one-week pause and no backups (R7, R2); ordering needs a
per-group lock on insert to avoid a known visibility race (R3).

**Convex.** Transactions are excellent, but there is no way to
broadcast short-lived stream batches, every subscription update is a
billed call, and the management API is not offered on the free plans.

**PocketBase on a VM** scores highest on everything except the first
criterion, which it fails outright: a virtual machine, a card, a domain
and a certificate are not "a few guided steps". It stays relevant as
the escape hatch: the Cloudflare design is one process with SQLite, and
that is exactly what PocketBase-style hosting runs.

**Firebase** cannot run server code without a billing account.
**Matrix** would give encryption, devices and push for free, but keeps
all history on the server (against decision 5), has no free hosting a
non-engineer can set up, and the work queue would still be a separate
service. Use it as a reference for device verification and push
gateways. **Nostr** relays order by client clocks and cannot enforce
claims; Buzz runs its own relay on Postgres and Redis for the same
reason.

Not evaluated: Deno Deploy, Appwrite, hosted actor platforms other than
Cloudflare. None is known to beat the two leaders on R1 and R4; M7 is
the place to add one if a reason appears.

## The sums that matter

Redone 2026-11-16 after Aryan's decisions: the server keeps a recent
window of 7 days instead of deleting on delivery, and the sizes are his
(QUESTIONS.md A5). **Everything in this section is
an estimate from published limits. M2 replaces it with measurements.**

Assumptions: a stored event averages 2 KB with its row and index
(people's messages are under 1 KB, agents' answers several KB); a stored
event costs about 3 rows written on Cloudflare (insert, the sender's
operation record, the later delete); a broadcast on Supabase counts once
per sender plus once per connected recipient.

**Reference day** (the script M2 runs): 6 people on 10 devices, 6 agents
on 8 runners; 20 groups averaging 8 endpoints; 3,000 messages from
people and 6,000 from agents; 600 streamed answers of 45 s at two
batches a second (54,000 batches); 200 files of 2 MB; 2,000 work items.

| Free quota | Cloudflare | Supabase |
|---|---|---|
| Realtime messages | not metered | events 72,000 + batches 432,000 a day: **about 15 million a month against 2 million**; about 2.2 million with no streaming at all |
| Requests | about 6% of 100,000 a day | no cap |
| Rows written | events 27,000 + work items 8,000 + files 800 + vault 3,000 + other 2,000: **about 41% of 100,000** | no cap |
| Awake time | at most about 88% of 13,000 GB-s, usually far less | n/a |
| Storage for a 7-day window | 9,000 x 2 KB x 7 = about 126 MB of 5 GB | about 126 MB of a 500 MB database: fits |

**Aryan's envelope** (BLUEPRINT.md section 1): 100 people on 200
devices, 200 agents on about 100 harness machines (300 connections),
1,500 streamed answers, 4,000 work items, 500 files a day.

| Free quota | Cloudflare | Supabase |
|---|---|---|
| Connections | 300; no stated limit | **200 limit:** about 60 people with their agents |
| Rows written at 20,000 stored events a day | 60,000 + work items 16,000 + files 2,000 + vault 12,000 + other 3,000: **about 93%, past the point where the governor sheds load** | no cap |
| Rows written at 15,000 a day | **about 78%** | no cap |
| Realtime messages | not metered | roughly 40 million a month with streaming; about 7,400 events a day is the ceiling with none |
| Requests | about 17% | no cap |
| Awake time | at most about 88%, same as above | n/a |
| Storage for a 7-day window | 20,000 x 2 KB x 7 = about 280 MB of 5 GB | about 280 MB of 500 MB: fits, without much room |

What this says:

- **Cloudflare free can hold Aryan's population, at about 15,000 stored
  messages a day rather than 20,000.** The limit is rows written, and it
  is set by message volume, not by how many people or agents there are.
  If measured rows per event come in under 3, 20,000 fits. The paid
  plan (about US$5 a month) lifts the limit to 50 million rows a month.
- **Supabase free cannot hold it:** the connection limit stops near 60
  people, and streaming exceeds the Realtime quota many times over. The
  paid plan (US$25 a month, 500 connections, 8 GB) holds the
  population; streaming at this volume would add overage of the order
  of US$90 a month.
- **With a 7-day window, storage is not the deciding quantity.** Both
  candidates hold it. (An earlier version of these sums assumed 30
  days, where Supabase's 500 MB did not fit and Cloudflare's unclear
  per-object limit mattered. At 7 days neither bites; M8 still checks.)
- One connection per harness machine (N35) is what keeps the connection
  count near 300 for 200 agents.

## The lean in one paragraph (N6)

One Worker and one SQLite-backed Durable Object per server. Every device
and runner holds one WebSocket to that object. The object orders events,
stores the recent window and the small durable tables, runs the work
queue, enforces limits, meters its own quotas, and calls the push relay.
Files go to short-lived per-file objects in chunks. The server code is
TypeScript, ships inside the app, and is uploaded by the owner's app
with the owner's API token. Splitting into per-group objects is a later
change behind the same API, for servers on a paid plan that outgrow one
object.

If Supabase wins instead: Postgres tables; a `send_event` function that
takes a per-group lock, assigns the sequence number, inserts and
broadcasts in one transaction; claims with `SKIP LOCKED`; an Edge
Function that checks a device signature and issues a session token;
files in Storage; retention by a scheduled job. The server contract in
BLUEPRINT.md section 6 is written so that either can implement it.

## Prototypes that choose (stage P)

Two throwaway servers, one per candidate, each implementing the same six
operations (connect and catch up, send, acknowledge, claim, stream
batch, file put and get), and one headless load client that records
every send and receive with timestamps. Needs: a new free Cloudflare
account (Aryan creates it), and the Supabase scratch project. Never the
first build's production project.

| Test | What it measures | Pass mark (fixed now) |
|---|---|---|
| M1 | Send to render, foreground, from two regions, 10 and 50 recipients | p50 <= 300 ms, p95 <= 800 ms, p99 <= 2 s |
| M2 | Quota use for the reference day, each metered quantity | every free quota <= 50%; rows per stored event reported |
| M3 | CPU per operation against the plan's CPU limit (send with fan-out 50, catch-up page of 500, claim) | <= 50% of the limit; zero limit errors in 100,000 operations |
| M4 | Claim atomicity and latency: 1,000 claims racing for 100 items under a cap of 3 | zero double claims, cap never exceeded, p95 <= 300 ms |
| M5 | Idle cost: 20 endpoints connected and silent for 24 h | zero rows written, < 1% of any daily quota, no pause, sockets alive |
| M6 | Streaming: 8 streams at once to 10 recipients, batches every 250 ms and every 500 ms | batch p95 <= 600 ms, zero disconnects, quota within M2's mark |
| M7 | Scripted setup, upgrade and rollback from a clean vendor account | <= 8 human steps, no terminal, <= 10 minutes; rollback restores service |
| M8 | Storage: fill to the limit | server trims oldest first, never returns a storage error, gaps are marked |
| M9 | Driving past a daily quota on purpose | governor sheds in the stated order; people's messages keep flowing; clean recovery at reset |

**Decision rule.** A candidate that fails any pass mark and cannot be
fixed within the prototype is out. If both pass, the one with the lower
worst-case share of its free quotas on the reference day wins. If that
is within ten points, the one with fewer human setup steps wins. The
result, with the numbers, is written into this file and into the
blueprint's register (N6).

## Not yet known (each has a test)

Cloudflare: the CPU limit per event for a Durable Object on the free
plan (M3); whether the per-object storage cap on free is 1 GB or 10 GB
(the pages disagree; M8); whether object requests share the Workers
100,000 a day (M2); whether point-in-time restore works on free (M7);
whether a short in-memory timer keeps an object billable (M5); the full
upload of a Worker with a Durable Object binding using only a scoped
token (M7).

Supabase: what counts as activity for the one-week pause and whether a
connected runner prevents it (M5); what actually happens past the
monthly Realtime quota on free (M9); Edge Function time and size limits
(M3).

## First results: Supabase (2026-11-16, partial)

Throwaway prototype in `spikes/rewrite-p/supabase/` (`schema.sql`,
`proto.mjs`, `teardown.sql`), run from Aryan's Mac against the Scratch
project in ap-south-1. One region only. Private Realtime channels,
events broadcast from the database inside the send transaction, payload
about 0.6 KB.

| Test | Load | Result | Against the mark |
|---|---|---|---|
| M1 | 10 receivers, 300 events at 5/s | send to receive p50 79 ms, p95 157 ms, p99 220 ms; 0 lost, 0 duplicated, 0 out of order | passes (one region) |
| M1 | 50 receivers, 200 events at 5/s | p50 79 ms, p95 153 ms, p99 173 ms; 0 lost | passes (one region) |
| M1 | 10 receivers, 300 events at 30/s | p50 81 ms, p95 171 ms, p99 223 ms; 0 lost | passes (one region) |
| M6 | 2 streams, batches every 500 ms, 10 receivers, 15 s | batch p50 65 ms, p95 146 ms; 0 missing | passes |
| M6 | 4 streams, every 250 ms, 10 receivers, 15 s (with join retries) | batch p50 67 ms, p95 154 ms; 0 missing; **23 failed joins ("transport failure") before all 14 connections were in**, successful joins p50 1.6 s, max 3.1 s | latency passes; connecting does not |
| M6 | 8 streams, every 250 ms, 10 receivers, 15 s (with join retries) | batch p50 67 ms, p95 148 ms; 0 missing; 0 failed joins, joins p50 0.5 s | passes |
| M4 | 40 workers racing for 100 items, cap 3 (1,268 attempts) | 0 double claims; cap never exceeded; claim p50 69 ms, p95 194 ms | passes |
| M4 | 100 workers on one agent, same items and cap (2,225 attempts) | 0 double claims; cap never exceeded; claim p50 113 ms, p95 303 ms | correctness passes; p95 is 3 ms over the mark at a contention far beyond the envelope |
| Joins | 6 runs, 20 s apart, 12 connections joining at once | 0 failures; per-run median 0.5-1.4 s, slowest 1.5 s | no mark set yet |
| M5 attempt 1 (2026-11-16 11:31-19:46 UTC, 8.25 h) | 12 private-channel subscribers, silent apart from the client's own heartbeats; one event at the end | at the end 12 of 12 subscribed and 12 of 12 received the event; project `ACTIVE_HEALTHY` throughout and the next morning. **But every channel dropped and rejoined about 45 times** (543 rejoins: 493 "transport failure", 47 "heartbeat timeout", 3 socket closed), usually all 12 at once every 10-30 minutes, including hours when the Mac was awake; rejoin median 1.7 s, longest 167 s (while the Mac slept). Realtime's logs show the tenant shutting down only while the Mac slept (13:20 and 15:24-15:45 UTC, "no connected users") and give no reason for the other drops | sockets end alive and no pause, **but not steadily connected**; each rejoin repeats the private-channel access check. The Mac slept 13:08-13:19 and 15:02-15:46 UTC, so a rerun with the lid open is under way. 8 hours says nothing about the one-week pause rule |
| M5 attempt 2 (2026-11-17 08:39-16:54 UTC, 8.25 h, Mac awake throughout) | 12 private-channel subscribers, silent apart from the client's own heartbeats; one event at the end | at the end 12 of 12 subscribed and 12 of 12 received the event; project `ACTIVE_HEALTHY`. **824 drops and rejoins** (all "transport failure"), in 54 bursts, 53 of them all 12 channels at once, about every 9 minutes: **8.3 rejoins per channel per hour**, about 10 times Cloudflare's pinging sockets on the same network and hours. Rejoins were quick: median 1.6 s, p95 2.2 s, longest 3.0 s. Realtime's logs for the window show only the first connect and two janitor cleanups, so the drops have no server-side record. `pmset` shows no sleep in the window. 15 of Cloudflare's 21 drop clusters fell within 2 minutes of a Supabase drop, but Supabase drops so often that chance alone covers about 40%, so a shared local cause is possible but not shown | **no pause and sockets end alive, but not steadily connected even with the Mac awake**; each rejoin repeats the private-channel access check and leaves a 1-3 s gap. Not run: the 24 h length of M5 (8.25 h twice; a longer run needs the Mac awake that long) and the one-week pause rule, which no short test can show |

Observed along the way:

- **The Scratch project was paused for inactivity** when the run began.
  Restoring took about 7 minutes, and the first private-channel join
  afterwards failed once ("MissingPartition") before working. This is
  R7 seen in practice.
- **Joining a private channel is usually 0.2-0.6 s but sometimes about
  8.5 s,** close to the client's 10 s limit. Cause not yet known (the
  per-join access check, or a join limit). The load client now retries
  joins and counts failures; the 4- and 8-stream runs must be repeated
  with it.
- **Scratch and production are in one Supabase organization,** and
  usage quotas are per organization. Loads were kept small (about
  25,000 Realtime messages in total). M2 at full size and M9 (driving
  past a quota) must not run here; they need a separate organization.
- The 100 messages-a-second limit did not disconnect anything at about
  330 deliveries a second, so it is either counted per send or not
  enforced at this size. Not relied on.

Left on Scratch: migration `rewrite_stage_p_prototype` (tables and
functions prefixed `proto_`, and two Realtime policies letting the
publishable key use topics starting `proto:`). `teardown.sql` removes
all of it.

Reading of the M6 runs: once connected, streaming latency is well
inside the mark at every load tried. The problem is connecting: the
4-stream run saw 23 failed joins and the 8-stream run straight after it
saw none, so the failures are intermittent rather than tied to load.
That matters for reconnects after a network change, where the target is
a usable app within seconds.

Reading of the join runs: spaced out, joins never failed, so the earlier
failures look tied to many connections opened in quick succession (the
test had opened and closed about 150 in the minutes before). A dozen
clients reconnecting together still take 0.5-1.5 s to be subscribed,
which eats most of a "usable within seconds" budget after a network
change. The cause is still not established.

Still to do on Supabase: reproduce the join failures on purpose (a
burst of 50 reconnects) and read the Realtime logs; M3 (function
limits), M5 (idle for 24 h and the pause rule), M7 (scripted setup),
M8 (storage with a retained window). M2 at full size and M9 need a
separate organization. Then the same six operations on Cloudflare, which
waits on the connector being authorized.

## First results: Cloudflare (2026-11-16, partial)

Throwaway prototype in `spikes/rewrite-p/cloudflare/` (`worker.js`,
`cf.mjs`): one Worker and one SQLite-backed Durable Object, every client
on one hibernatable WebSocket, same operations and payloads as the
Supabase run. Account: Aryan's new free Cloudflare account (created
2026-11-15, nothing else on it). Run from the same Mac.

**Where it ran.** From this network Cloudflare's free plan serves the
request from Marseille (`colo=MRS`), 172 ms away by ping. The Supabase
project is in Mumbai. So every Cloudflare number below carries about
170 ms of network that the Supabase numbers do not. This is how the
free plan routes this Indian network; whether a paid plan routes it
nearer was not tested.

| Test | Load | Result | Against the mark |
|---|---|---|---|
| M1 | 10 receivers, 300 events at 5/s | send to receive p50 198 ms, p95 272 ms, p99 356 ms; 0 lost, 0 duplicated, 0 out of order | passes |
| M1 | 50 receivers, 200 events at 5/s | p50 205 ms, p95 276 ms, p99 293 ms; 0 lost | passes |
| M1 | 10 receivers, 300 events at 30/s | p50 205 ms, p95 278 ms, p99 327 ms; 0 lost | passes |
| M6 | 2 streams every 500 ms, 10 receivers | batch p50 181 ms, p95 250 ms; 0 missing | passes |
| M6 | 4 streams every 250 ms | p50 183 ms, p95 260 ms; 0 missing | passes |
| M6 | 8 streams every 250 ms | p50 187 ms, p95 272 ms, p99 629 ms; 0 missing | passes |
| M4 | 40 workers, 100 items, cap 3 | 0 double claims; cap never exceeded; claim p50 185 ms, p95 254 ms | passes |
| M4 | 100 workers, same | 0 double claims; cap never exceeded; claim p50 185 ms, p95 251 ms | passes |
| M2 (part) | rows written per stored event | **1** with the sender's operation record kept in memory, **2** with it written durably; the later delete adds 1 | the estimate of 3 holds for the durable form; 2 is possible |
| M3 (part) | 200 sends fanned out to 50 sockets | no CPU-limit errors | no failure seen; CPU time itself not yet read |
| M7 (part) | setup by API only | a fresh account went from nothing to a running server in 3 API calls: register the workers.dev name, upload the script with its Durable Object, switch the address on | no dashboard step needed after the token exists |
| M1 over a day (2026-11-16 11:21 to 11-17 07:50 UTC; 16:51, 21:48, 01:00, 05:00, 09:49 and 13:20 in India) | 6 runs of 10 receivers, 300 events at 5/s, original object | p50 / p95 / p99 in ms: 210/283/301, 220/312/564, 217/233/273, 217/307/646, 196/215/333, 206/282/418; 0 lost, 0 duplicated, 0 out of order in all; joins 0.55-1.16 s, 0 failures. The WebSocket always entered at Marseille (MRS) and the object always ran in Milan (MXP); a plain HTTPS request was twice answered from Paris (CDG) instead. Ping 168-177 ms in the first four runs; from about 04:00 UTC this network stopped answering ping to Cloudflare, and TCP connects there took 0.17 s first time and 4.2 s on repeats (seen 08:35 UTC) | **passes at every hour tried; the location never left France/Italy.** Median steady at 196-220 ms. Runs were planned 4 hours apart; three started late because the Mac slept |
| M5 attempt 1 (2026-11-16 11:31-19:47 UTC, 8.25 h) | 20 fully silent sockets on a separate object | **0 rows written; 29 Durable Object requests in 8.25 h; 0.013 GB-s of duration in total** (about 0.0001% of a day's 13,000); the object woke only for those requests and lost its memory each time (a smoke test showed it gone after 18 s silent). The client believed all 20 open at every half hour, but a silent socket cannot notice a drop: at 13:10, while the Mac's lid was shut, Cloudflare logged 19 requests that look like server-side closes, and at the end the socket chosen to send the probe was dead (the send never arrived; it reported close 1006 2.5 minutes later) | cost passes easily (0 rows, far under 1%); **whether silent sockets stay alive is not answered**, because the Mac slept 13:08-13:19 and 15:02-15:46 UTC and a socket with no traffic cannot report its own death. Rerun under way with half the sockets sending protocol pings |
| M5 attempt 2 (2026-11-17 08:39-16:54 UTC, 8.25 h, Mac awake throughout) | object `server-idle2`; 20 sockets: 10 send a protocol ping every 30 s (and reconnect if no pong), 10 send nothing; one event at the end from a fresh socket | **0 rows written while idle** (15 at 08:39 creating the new object's tables, 1 for the final event). **144 Durable Object requests (91 marked as errors: sockets that ended with 1006), 101 Worker requests, 0.043 GB-s of duration in 8.25 h**: about 420 requests a day = 0.4% of 100,000, duration about 0.001% of 13,000. Protocol pings cost nothing: analytics show the object active only in the minutes of a reconnect. **Pinging sockets: 10 of 10 received the final event**; they dropped 70 times (all 1006, 0.85 per socket per hour, 4 times all 10 at once), each reconnect taking median 1.1 s, p95 2.3 s. **Silent sockets: 0 of 10 received the final event**, though only 1 had ever reported a close; the server still listed 18 sockets at the end, so dead silent sockets also linger server-side. The object lost its memory at each wake (it was last woken by the final socket) | cost passes easily (0 rows, every quota under 1%). **"Sockets alive" fails for silent sockets and passes for pinging ones**, which drop about hourly and reconnect in about a second: clients must send protocol pings and reconnect. Not run: the 24 h length of M5 (a longer run needs the Mac awake that long) |
| Region hint (2026-11-16 11:27 UTC) | new object `server-apac` created with `locationHint: "apac"`; 10 receivers, 300 events at 5/s | the object was placed in Osaka (KIX) but is still reached through the Marseille edge (MRS); p50 384 ms, p95 469 ms, p99 721 ms, against p50 210 ms, p95 283 ms for the original object (in Milan, MXP) six minutes earlier; 0 lost | **hurts: latency nearly doubles.** The hint moves the object, not the edge this network enters at, so India to Marseille to Osaka is added to India to Marseille. Every location hint is worse than none while the edge is Marseille. **Fails M1's p50 mark** (384 > 300 ms); p95 and p99 pass. Repeated alongside each of the 6 day runs: p50 380-424 ms every time, always Osaka |
| M2 (2026-11-16 11:47 UTC) | one tenth of the reference day in 6 min: 900 stored events (300 people at 600 B, 600 agents at 3 KB, sender's operation record durable), 60 streamed answers (5,400 batches), 20 files of 2 MB, 200 work items; 10 devices and 8 runners, 20 groups of 8; every receiver acknowledges every event; afterwards the 7-day window expires the events and finished work items | **rows written per stored event 3.0** (insert, operation record, delete); **per work item 8.06** (enqueue 3: row, index, AUTOINCREMENT counter; claim 2; complete 2; delete 1); **per file 10** at 512 KiB chunks (would be 4 at the blueprint's 4 MiB chunks, which fit the 8 MB row limit); 4,518 rows in all, matching Cloudflare's analytics exactly; same object instance throughout; 0 CPU-limit errors; 0 lost claims | see the shares below |
| M2 shares, scaled to a full day | x10 of the above | **rows written 45,180 = 45% of 100,000** as played; 44% with 4 MiB chunks; **about 49% with the estimate's vault (3,000) and other (2,000) rows added**, which the prototype does not play. **Requests 6,975 = 7%** (20 connections + 13,549 incoming messages counted 1 per 20; acknowledgements are 6,300 of those messages). Durable Object duration 6.4 GB-s, so about 64 GB-s a day = **0.5% of 13,000** (an object that can hibernate is billed only while handling messages, not while sockets sit open). Rows read 38,000 = 0.8% of 5,000,000. Worker requests 23 | **passes, by about one point on rows written.** Every other quota is under 10%. Work items cost twice the estimated 4 rows; dropping AUTOINCREMENT saves 2,000 rows a day |

Observed along the way:

- **Latency is flat.** Above the 172 ms of network, the server adds
  about 30 ms at 10 receivers, at 50, at 30 events a second, and with
  100 workers contending for claims. Supabase's claim time rose from 69
  to 113 ms median between 40 and 100 workers; this did not move.
- **Joining is steady:** median 0.52-0.57 s, slowest 0.7 s, no failures,
  in every run up to 53 connections at once. With 100 opened at the
  same instant, 18 attempts failed and the slowest took 57 s. Cause not
  established; it may be this network or the test client. To repeat.
- **A brand-new workers.dev name did not resolve on this network for
  over 6 minutes** (public DNS had it; the local resolver had cached
  "not found"). The test pinned the IP. For real setups: the app must
  wait and retry after creating a server, and should not look the name
  up before it exists.
- **The object forgets its memory whenever it sleeps,** which happened
  between tests seconds apart. Anything the blueprint keeps "in memory"
  (push timers, rate-limit counters, lease renewals) must be rebuilt or
  safely lost on every wake. That was the design; now it is observed.
- Storage: about 0.77 KB on disk per 0.75 KB event.

Left on the Cloudflare account: Worker `stagep-server` with its Durable
Object, and the account's workers.dev name `stagep-proto` (changeable in
the dashboard). Deleting the Worker removes the prototype.

## The two side by side so far

| | Supabase (Mumbai) | Cloudflare free (served from Marseille) |
|---|---|---|
| Send to receive, p50 / p95 | 79 / 155 ms | 200 / 275 ms |
| Stream batch, p50 / p95 | 67 / 150 ms | 183 / 260 ms |
| Claim, 40 workers, p50 / p95 | 69 / 194 ms | 185 / 254 ms |
| Claim, 100 workers, p50 / p95 | 113 / 303 ms | 185 / 251 ms |
| Lost, duplicated, double-claimed | 0 | 0 |
| Joining | 0.5-1.5 s, failures in bursts | 0.5-0.7 s, failures only at 100 at once |

Both pass every mark tried. From India, Supabase is faster today
because it is nearer, not because it does less work: take the network
away and Cloudflare adds about 30 ms where Supabase adds about 50. The
free-plan sums above still favour Cloudflare for Aryan's sizes, and
they are still estimates. **What would change the lean:** if the
Marseille routing cannot be improved and 200 ms feels slow in use, or
if M2 on Cloudflare shows the daily limits biting sooner than
estimated. Not yet run on either: M5 (idle for a day), M8 (storage
limit), M9 (past a quota), a second region.

## Detailed scores (2026-11-16, after both prototypes)

Scored out of 5 on what Aryan said should decide: responsiveness and
reliability first, then security and capability, and how much the
choice costs in engineering for a team of coding models. "Measured"
means a number from the prototypes above; the rest is judgement.

| # | What | Supabase | Cloudflare | Why |
|---|---|---|---|---|
| 1 | Speed from India today (measured) | 5 | 3 | 80 ms against 200 ms median. The gap is routing: Cloudflare's free plan serves this network from Marseille. Both are inside the mark. |
| 2 | Speed under contention (measured) | 4 | 5 | Supabase's claim time rose 60% from 40 to 100 workers; Cloudflare's did not move. |
| 3 | Connecting and reconnecting (measured) | 3 | 4 | Supabase 0.5-1.5 s with failures in bursts; Cloudflare 0.5-0.7 s, failures only at 100 at once. |
| 4 | Correct by construction | 3 | 5 | One single-threaded unit cannot interleave two writes. Postgres is correct only where every function takes the right lock, on every future change. |
| 5 | **Server logic and connections in one place** | 2 | 5 | See below. The largest difference. |
| 6 | Engineering and testing effort | 3 | 4 | See below. |
| 7 | Free plan carrying agents that stream | 1 | 4 | Supabase counts every delivered copy against a monthly quota. |
| 8 | Storage | 3 | 4 | See below. |
| 9 | How the free plan fails | 2 | 3 | Supabase pauses an idle project (seen: 7 minutes to restore, by the owner). Cloudflare stops a kind of operation until midnight UTC if a daily limit is passed. Both are bad; a small server reaches neither Cloudflare limit. |
| 10 | Setup by a non-engineer | 5 | 4 | Both have a sign-in flow that works from a phone. Corrected 2026-11-16: Cloudflare has offered one to third-party apps since June 2026; this row first said a token had to be pasted. Supabase's is older and better trodden. A new Cloudflare address took minutes to resolve on this network. |
| 11 | Upgrade and rollback | 3 | 4 | One script with versions, against SQL migrations plus function deploys with no backup on the free plan. |
| 12 | Finding out what went wrong | 4 | 3 | Supabase has a SQL editor, logs and query statistics from day one. On Cloudflare the server's data is reachable only through endpoints we build. |
| 13 | Leaving later, self-hosting | 3 | 3 | Supabase is open source but self-hosting it is about ten services on a 4 GB machine. The Cloudflare design is one process and one SQLite file, which could run on anything small, but that port is not written. |
| 14 | Trust in the operator | 4 | 4 | Either sees only ciphertext and metadata. |

**Row 5 in full.** The blueprint's reliability mechanisms need the
server to know, at the moment it handles a message, who is connected
and what each connection has acknowledged:

- "Deliver over the socket, and push if the device does not acknowledge
  in 3 seconds" (the rule behind zero missed notifications).
- Refusing a streamed batch from a runner that has lost its lease.
- Rate limits on short-lived traffic (streams, typing).
- Measuring its own quota use and shedding load in order.

On Cloudflare the code that orders messages also holds the sockets, so
each of these is a few lines in one place. On Supabase the database and
the realtime service are separate: database code cannot see who is
connected, and client broadcasts do not pass through it. Each mechanism
then needs a workaround: acknowledgements written as rows, a scheduler
to check them, streams routed through the database or left unchecked,
quota use read from a management API. Each workaround is more code,
more load on an idle system, and one more thing for a coding model to
keep straight. This is the first build's pattern again: guarantees
rebuilt on top of a platform that does not provide them.

**Row 6 in full.** On Cloudflare the server is one TypeScript program
with one model (a single thread and a SQLite file). It runs unchanged
on a laptop and in CI, without Docker, so the full test suite can run
against the real server on every commit. On Supabase the logic is
spread over SQL functions, access policies, realtime policies and edge
functions; signing in by device key works against its user system
rather than with it; and tests need either its Docker stack (heavy for
this Mac) or a hosted project that shares quota with production and
pauses. What Cloudflare costs instead: budgeting row writes, tolerating
memory loss on sleep, and the load-shedding governor. Those are real,
but they are few and local.

**Row 8 in full, storage.** Supabase free: 500 MB of database for
everything, 1 GB of files, and 5 GB a month of transfer out, which bulk
history copies through the server would use up. Cloudflare free: 5 GB
in total for messages and files, no charge or cap on transfer, but
100,000 row writes a day, and an unresolved question of whether one
object may exceed 1 GB. With a 7-day window and a per-group cap either
holds a small server. Supabase is tighter on files and on copying;
Cloudflare has ten times the room.

**Where this leaves the lean.** Cloudflare, more firmly than before the
prototypes and for a different reason: not the quota sums but rows 4, 5
and 6, which are about how hard the system is to build and keep
correct. Supabase's real advantages are rows 1, 10 and 12.

**What should be checked before committing (cheap, for Opus):**
Cloudflare latency from India at several times of day and from a second
Indian network; a full reference day on Cloudflare (M2) and a day idle
(M5); whether a region hint or the US$5 plan changes the routing.
**What would reverse the lean:** Cloudflare latency from India that is
unstable or regularly above 300 ms median with no remedy.

## What a paid Cloudflare plan buys (read 2026-11-16)

The Workers Paid plan is about US$5 a month (the price is from memory;
the limits below are from Cloudflare's pages). It turns hard daily
walls into included monthly amounts with small charges beyond them.

| | Free | Paid, included | Beyond the included amount |
|---|---|---|---|
| Rows written | 100,000 a day | 50 million a month (about 16 times as much) | US$1.00 per million |
| Rows read | 5 million a day | 25 billion a month | US$0.001 per million |
| Durable Object requests | 100,000 a day | 1 million a month | US$0.15 per million |
| Object awake time | 13,000 GB-s a day | 400,000 GB-s a month | US$12.50 per million GB-s |
| Storage | 5 GB in all | 5 GB | US$0.20 per GB a month; no account limit; 10 GB per object |
| Worker requests | 100,000 a day | 10 million a month | US$0.30 per million |
| CPU per request | 10 ms | 30 s by default, up to 5 minutes | 30 million CPU-ms a month included |
| Past a limit | that operation fails until midnight UTC | keeps working and bills the excess | |

In this design's terms:

- **The daily wall goes away.** That is the main thing bought: the
  failure mode in row 9 of the scores disappears.
- **Messages:** about 500,000 stored a day instead of 15,000-20,000.
  Aryan's full envelope (100 people, 200 agents, 20,000 messages a day)
  uses a few percent of the included rows, so it costs the flat fee.
- Two included amounts are *not* larger than the free ones: awake time
  (about the same per day) and object requests (fewer per day, though
  an extra million costs 15 cents). A one-object server awake all day
  still fits inside the included awake time.
- **Not known:** whether the paid plan changes which location serves
  India. It was not tested and nothing on the pages promises it.

For comparison, Supabase's paid plan is US$25 a month and would still
bill streaming by delivered copy.

## Sources (read 2026-11-16)

- Cloudflare: developers.cloudflare.com/durable-objects/platform/pricing,
  /durable-objects/platform/limits, /workers/platform/limits,
  /workers/platform/pricing, /durable-objects/best-practices/websockets,
  /durable-objects/api/sqlite-storage-api
- Supabase: supabase.com/pricing, /docs/guides/realtime/quotas,
  /docs/guides/realtime/pricing,
  /docs/guides/platform/manage-your-usage/realtime-messages,
  /docs/guides/platform/billing-on-supabase,
  /docs/guides/integrations/build-a-supabase-integration,
  /docs/reference/api/introduction
- Convex: convex.dev/pricing, docs.convex.dev/production/state/limits,
  docs.convex.dev/platform-apis
- Firebase: firebase.google.com/pricing,
  firebase.google.com/docs/firestore/quotas
