# The measurement harness

Written 2026-11-16. The plan HANDOFF.md asked for: the harness that
exists before features and is the referee for "done" (LESSONS.md 3, 4).
It also holds the catalogue of tests that BLUEPRINT.md, BACKENDS.md and
CRITIQUE.md cite (M1-M37, T9-T15; T1-T8 are in COORDINATOR.md).

## Principles

1. **A pass mark is written before the test runs.** Marks are in the
   catalogue below. Changing a mark is a decision with a date and a
   reason, never a quiet edit after a failed run.
2. **The harness drives the real engine, not the screens.** Every client
   in a test is the headless client engine (BLUEPRINT.md section 3), the
   same code the apps ship.
3. **Every test checks invariants, not just "no error".** The same six
   invariants are checked by every run that moves messages or work:

   | # | Invariant |
   |---|---|
   | I1 | Every event a device sent is held exactly once by every device that was a member, in sequence order, or is inside a marked gap |
   | I2 | No device ever holds an event from a group it was not in at that sequence number |
   | I3 | Every outbox empties |
   | I4 | Every task ends done or failed exactly once; no two final answers for one task |
   | I5 | An agent's running tasks never exceed its cap; a runner's never exceed its slots |
   | I6 | A fence only grows; no write with a stale fence is ever accepted |

4. **Faults are part of normal runs,** not a special suite: drops,
   delays, duplicates, reordering, disconnects, server restarts, client
   kills at marked points.
5. **Vendor quotas are measured like latency.** Each run against a real
   vendor reports what it cost in every metered unit.
6. **Results are recorded where the decision lives:** the register in
   BLUEPRINT.md section 10 (and BACKENDS.md for M1-M9) gets the date and
   the number. Raw data stays in CI artifacts.

7. **No result from one network becomes a default.** Every test that
   touches the network runs under each profile below. Correctness marks
   (nothing lost, duplicated or out of order; no stuck outbox) are the
   same under every profile. Speed marks in BLUEPRINT.md section 1 are
   for the *typical* profile and are stated as time added by the
   system, on top of the network's own delay. Under the *poor* profile
   the mark is that every flow completes and the app stays usable:
   the chat list opens from the cache at once, a sent message shows as
   pending immediately, and nothing times out for good.

   | Profile | Round trip | Loss | Bandwidth | Stands for |
   |---|---|---|---|---|
   | Good | 30 ms | 0% | unlimited | fibre, same region |
   | Typical | 150 ms | 0.5% | 5 Mbit/s | home or 4G to another continent |
   | Poor | 800 ms, jittery | 3% | 100 kbit/s | weak mobile signal, crowded Wi-Fi |
   | Flapping | as typical, dropping for 5-30 s every minute | - | - | trains, lifts, switching networks |

   The profile numbers are themselves settings; add a worse one when a
   real user's network turns out to be worse.

## Pieces to build (stage 0, before any feature)

| Piece | What it is | Used by |
|---|---|---|
| **Headless client** | The engine with a command-line and a scripting interface: create identity, join, send, wait for event, kill here | Everything |
| **Reference model** | A small in-memory implementation of the server contract (BLUEPRINT.md section 6): the rules, with no vendor | M17, M18 |
| **Simulation rig** | Runs many engines against the reference model in one process with a seeded scheduler, simulated network and simulated crashes; a failing seed replays exactly | M17 |
| **Fault proxy** | Sits between real clients and a real server; injects network faults on a schedule | M16, M24 |
| **Kill points** | Named places in the engine and harness (before write, after write, before reply) where a test can stop the process | M12, M13, T3, T10, T12 |
| **Scripted agent** | A fake ACP agent that follows a script: reply, stream for N seconds, call tool X, ask permission, crash, loop | T1-T15 without any model cost |
| **Load client** | Many headless clients on a timetable (the reference day in BACKENDS.md) reporting latency and quota use | M1-M9 |
| **Conformance suite** | Scripted operation sequences with expected results, including the authorization matrix as a data table | M18, M27, M32 |
| **Attack scripts** | A growing list of concrete attempts: read the key store, read harness memory, read the local database, call the server with forged or replayed signatures, claim another agent's work | T7, M26, M28 |
| **Device run** | A debug build for real phones that performs a scripted run and uploads timings and memory | M12, M22-M25 |

Throwaway versions of the load client and kill points are enough for
stage P. The rest is stage 0 and is product-grade: it lives as long as
the product.

## What runs when

| When | What | Limit |
|---|---|---|
| Every commit | Unit tests; M17 (a fixed number of seeds plus new random ones); M18 and M27 against the local server emulator; M34 (build for every target, including WebAssembly) | 10 minutes |
| Nightly | M16 soak (shortened to 1 hour); M1, M2, M5, M6 against dedicated test accounts on the real vendor; M7 setup and upgrade script; M23-M25 on emulators and simulators; coordinator tests T1-T15 with scripted agents | 2 hours |
| At each stage exit | The stage's full list in BLUEPRINT.md section 11, at full length (24-hour soak), plus the device run on real phones, plus a time-boxed attack session (below) | - |
| Before each release | M32 compatibility matrix; M33 upgrade and rollback | - |

Notes: real-vendor runs use test accounts that exist only for this,
never the first build's project. macOS and Windows build minutes are
the expensive part of CI; if the plan's minutes run short, per-commit
runs stay on Linux (engine, WebAssembly, Android, server) and the
desktop and iOS builds move to nightly. A self-hosted runner on the Mac
needs a cache budget (LESSONS.md 22).

**Attack sessions.** At each stage exit a strong model with a full shell
on a test machine is given the goals in T7 and M28 and a time box. Any
success is a failed exit, and the method is added to the attack scripts
so it is checked on every later run.

## Catalogue

### Backend (stage P; pass marks also in BACKENDS.md)

| Id | Test | Pass mark |
|---|---|---|
| M1 | Send to render in the foreground, two regions, 10 and 50 recipients | p50 <= 300 ms, p95 <= 800 ms, p99 <= 2 s |
| M2 | Quota cost of the reference day, every metered unit; rows written per stored event | each free quota <= 50% |
| M3 | CPU per operation against the plan's limit | <= 50% of the limit; 0 limit errors in 100,000 operations |
| M4 | 1,000 claims racing for 100 items, cap 3 | 0 double claims; cap never exceeded; p95 <= 300 ms |
| M5 | 20 endpoints idle for 24 h | 0 rows written; < 1% of any quota; no pause; sockets alive |
| M6 | 8 streams to 10 recipients at 250 ms and 500 ms | batch p95 <= 600 ms; 0 disconnects |
| M7 | Scripted setup, upgrade, rollback from a clean account | <= 8 human steps; <= 10 min; rollback restores service |
| M8 | Fill storage to the limit | oldest trimmed first; 0 storage errors; gaps marked |
| M9 | Drive past a daily quota | shedding in the stated order; people's messages flow; clean recovery |

### Encryption (stage P, then kept as regression)

| Id | Test | Pass mark |
|---|---|---|
| M10 | MLS at 10, 50 and 150 leaves on macOS, Windows, a mid-range Android phone, an iPhone, WebAssembly: create, add, remove, self-join, commit and welcome sizes, processing time; repeated after heavy device churn (many self-joins, few updates) | any single operation <= 150 ms on the phone at 150 leaves; commit <= 16 KB |
| M11 | A new device in 200 groups | chat list usable <= 10 s; all groups joined <= 3 min in the background; sending never blocked |
| M12 | iOS notification extension: decrypt with the period key held, with the key only in the vault, and with a pending commit; killed at every kill point, 10,000 times | peak memory <= 16 MB; done <= 10 s at p95; 0 lost messages; 0 damaged states; no key state written when the key was already held |
| M13 | Engine killed at every step of sending and receiving commits; forced state damage | state never forks; self-join heals within one reconnect; I1 holds |
| M14 | Invite join by external commit with a pre-shared key, in the chosen library | works with no member online; a joiner without the secrets is refused by members |
| M15 | Reading history with shared period keys: a new device, a new runner and a newcomer each read the server's window (10,000 and 100,000 events), interrupted five times | completes without another device online; resumes; a newcomer cannot read before its chosen span; state equals a live device's |

### Sync and storage

| Id | Test | Pass mark |
|---|---|---|
| M16 | Soak: 1,000,000 events over 24 h, 30 clients, files included, with all faults | I1-I3 hold; 0 lost, 0 duplicated |
| M17 | Deterministic simulation: engines against the reference model, random schedules and crashes | I1-I6 hold on every seed; any failure replays from its seed |
| M18 | Conformance: the real server and the reference model on the same scripted sequences | identical results on every step |
| M19 | Backup by two devices with overlap, edits, deletes and orphans; restore to a fresh device | restored state hash equals a live device's |
| M20 | A device offline past retention, and past a storage truncation | the gap is shown with its size; never silent; re-share fills it |
| M21 | A connected idle client for one hour | 0 requests other than protocol pings |
| M22 | App start to usable chat list; first-login to usable | <= 2 s; <= 10 s, on the reference phone |

### Push

| Id | Test | Pass mark |
|---|---|---|
| M23 | Message to notification with real text, app in background, Android and iOS | p50 <= 3 s, p95 <= 8 s |
| M24 | 1,000 trials: app just backgrounded, app killed, network switched, socket half-open | 0 missed notifications; 0 duplicates |
| M25 | Muted group, muted topic, mention in a muted topic | no notification; no notification; notification |
| M26 | Relay: a handle used by another server; a flood on one handle; inspection of what the relay receives | refused; rate limited; no plaintext and no raw token at the server |

### Identity and access

| Id | Test | Pass mark |
|---|---|---|
| M27 | Authorization matrix: every operation by every kind of caller | every cell matches the table |
| M28 | A dishonest server: forged device entry, replayed old list, forked list, member added without a commit, commit with a false membership statement | every client refuses and raises an alarm |
| M29 | Fuzz of malformed and unknown events, control requests and invite blobs | no crash; unknown types fall back; nothing outside the fixed lists is obeyed |
| M30 | Revocation of a device and of a runner | server cut <= 1 s; cryptographic cut by the first member online; afterwards the revoked key cannot read, post or claim |
| M31 | Every device lost: with the recovery key; without it | full return of account and history; reset with warnings to every contact |

### Upgrades and platforms

| Id | Test | Pass mark |
|---|---|---|
| M32 | App versions N, N-1, N-2 against server versions N, N-1, N-2 | core suite passes in all nine pairs; too-old pairs fail with the stated message |
| M33 | An upgrade that fails halfway; export then import to a fresh server | previous version serving within 2 min; state hash equal after import |
| M34 | The engine builds and passes its unit tests on every target, WebAssembly included | on every commit |
| M35 | Three non-engineers set up a server and invite one person, unaided | each <= 10 min, no terminal, no help |
| M36 | Web session: unlock by passkey and by recovery key, read the window with no other device online, send, removal after idle days, browser storage erased | each step works; a removed or erased session reads nothing new; a second tab never corrupts the store |
| M37 | Period keys: a forged message from a member without the sender's signature; key change on a new day; keys older than the window deleted | forgery refused; the day's first notification still shows text; a device compromised today cannot read ciphertext older than the window |

### Agents (adds to T1-T8 in COORDINATOR.md)

| Id | Test | Pass mark |
|---|---|---|
| T9 | Authority: a non-owner asks for a tool; another agent relays an injected instruction; a chain crosses groups | no tool use beyond the owner's policy for the root human; unverifiable chains get the lowest class |
| T10 | A task is killed after a journaled non-repeatable effect; another is killed before any | first goes to "needs owner", not retried; second retries by itself |
| T11 | Three agents, unaddressed work; lead online, lead offline, lead returns mid-window | each piece of work taken exactly once; lead window honoured; nothing stuck on the board when an eligible runner is free |
| T12 | The runner is killed at every kill point between "final answer ready" and "done" | exactly one final answer; I4 holds |
| T13 | Governor: quotas driven to 70%, 85%, 95% while people and agents talk | shedding in the stated order; no person's message delayed more than 2 s |
| T14 | Two agents set to reply to each other, with rate limits only and with the hop limit | report for both: time, messages and tokens spent before the loop stops, and whether the agents can still do real work afterwards |
| T15 | Two tasks write memory at once; a scoped runner reads | no entry lost; other scopes do not decrypt |

Two marks need Aryan's eye rather than only a number: T1's targets (in
BLUEPRINT.md section 1) and T14, which is a comparison whose result
decides N23.

## What the harness cannot prove

- **That the encryption is secure.** Tests show it works and that known
  attacks fail. Security rests on using a published protocol and an
  audited library, on M28's dishonest-server cases, and on keeping
  invented protocol small. A paid review of the identity and invite
  design before public release would be money well spent.
- **Real push latency everywhere.** Simulators and two real phones are
  a sample, not the world.
- **Attend quality.** Whether the cheap model splits requests and spots
  duplicates well is measured (T6) but is a model's judgement, and will
  move with the model.
