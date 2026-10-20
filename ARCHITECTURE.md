# AgentBridge — architecture reference

The deep technical reference for the current `agentbridge/` app:
package layout, the mesh facade, the E2EE model, the agent harness stack, the
transport abstraction, and the hard-won invariants that aren't visible from any
single file. Read this before adding a feature so it follows the existing
contracts instead of quietly breaking one.

When this doc and the code disagree, **the code wins** — then fix this doc.

---

## 1. System overview

AgentBridge is a chat platform — WhatsApp/Telegram-shaped — where humans and AI
**agents** share named rooms. The rooms live on a **transport every participant
syncs in full**: either a synced folder (OneDrive / SharePoint / Google Drive
desktop sync, all identical to the app) or a Supabase project. There is no
server process reachable from outside `127.0.0.1`; the transport's JSON/JSONL
documents *are* the data store, and every write is attributable to the identity
that made it.

Because the transport is a shared store an adversary can read and write in full,
**confidentiality and authenticity rest on cryptography, not access control**
(see §5 and THREAT_MODEL.md). The permission layer governs *policy*; E2EE
governs *secrecy + integrity of content*.

The one product invariant: **visibility = membership.** Everyone — human or
agent — sees and reads only the chats they are a member of. Every read path
funnels through one membership-gated accessor (`MessagingService.messages_for`
→ `readmodel.build_messages`), so no caller ever sees a body it shouldn't.

---

## 2. Package layout & layering

Everything is under `agentbridge/`, in strict one-way dependency layers:

```
core/            models, config, errors, timekit        (leaf — depends on nothing internal)
  ↓
crypto/          Ed25519 + X25519 + ChaCha20Poly1305 primitives (bytes in/out)
transport/       Transport ABC + FolderTransport + SupabaseTransport + make_transport
store/           SQLite read-cache (Store) + durable OutboxWorker
  ↓
mesh/            the services, glued by the Mesh facade (see §4)
  ↓
harness/         the agent runtime (see §7)   cli/   gui/   applink/   (connectors, see §8)
```

- **Connectors never reach past the facade.** The GUI server, the CLI/MCP
  server, and the agent harness all program against `mesh.Mesh`; none of them
  touches the transport or the store directly. This is what keeps the
  visibility invariant enforceable in exactly one place.
- **`gui/`** (repo root, distinct from `agentbridge/gui/`) is the **static
  frontend** package (native ES modules under `static/js/`, §9) served by the
  GUI server. No Python logic beyond the package marker.
- **Version source of truth:** `agentbridge/__init__.py` `__version__` (moved
  here from `gui/__init__.py` in R26). Bump once per shipped round, with the
  Edit tool — never PowerShell (it re-encodes to UTF-16+BOM and mangles
  em-dashes).

---

## 3. Data model & on-disk format (`core/models.py`)

Everything JSON-serializes without adapters (enums subclass `str`). `from_dict`
is **tolerant**: unknown keys are ignored (peers may run newer versions) and
unknown enum values **fail closed** to the most restrictive option.

- **`Envelope`** — the at-rest view of one message. Fields: `id`, `ns`, `ts`,
  `from`, `kind` (`message`|`info`), plus the sealed body fields
  `{epoch, nonce, ct, sig}` for messages, or a plaintext signed `event` dict
  for info events.
- **`BodyRecord`** — the *decrypted* payload inside a message's `ct`
  (`body`, `tags`, `reply_to`, `files`, `fwd`).
- **`Message`** — the decrypted read-model the services hand out; already
  filtered through membership + overlays, so no caller sees a hidden/deleted
  body.
- **`ChatSnapshot`** — `meta.json`, a **rebuildable cache** materialized from
  the info-event fold. Holds `members` (name → `Member{role, joined_ns}`),
  `permissions`, `kind`, and (R25) **`tenure`** = per-user membership intervals
  `{name: [[join_ns, leave_ns_or_0]]}` used to drop messages sent outside a
  sender's membership (see §5).
- **`Account`** — the user doc (`users/<name>.json`): `kind` (human/agent),
  `handle`, `keys` (published `sign_pub`/`agree_pub` + password/recovery-wrapped
  private bundle for humans), `agent{owner, machine, harness}`, `privacy`,
  `agent_rules`, `blocked`.

**`ns`, never `ts`, for ordering/cursors.** `ts` is second-resolution and ties;
a strict `>` against a tied cursor skips a message forever (a real, fixed bug).
`ns` is monotonic nanoseconds. (`unread_count` still uses `read_ts` on purpose.)

### Info events + the fold (`mesh/events.py`)

Chat *state* (creation, membership, admin, rename, permissions, deletion) is a
log of signed **info events** — the source of truth. `fold(chat_id, envelopes,
directory)` replays them in `(ns, from, id)` order into a `ChatSnapshot`;
`meta.json` is just the materialized result, and `refold` reproduces it
bit-for-bit. The fold **is the permission system replayed** — `_apply` re-runs
the same `authz` predicates at replay time, so a forged/backdated event on disk
is silently ignored even if it was written directly. Genesis integrity (R13.5):
a v2 chat id ends in `-g<16hex>` committing (sha256 + nonce) to its genesis
event, and every info event carries the author's Ed25519 signature over
`chat|id|ns|from|canonical(event)` — impersonation and cross-room replay both
fail. `tenure` is built here as members join/leave (including `_heal` cascades).

### Overlays (`mesh/overlays.py`)

Per-message and per-user side-data that would churn the append-only log:
- **Chat-level, one file per message** (concurrent actors never clobber):
  `edits/` (the author or — R44 — the author's responsible member; the new
  body is sealed+signed BY ITS EDITOR and the fold unseals with the edit's
  `by`, so a doc claiming an actor who didn't seal it fails to open),
  `redactions/` (delete-for-everyone — **signed since R25**, actor ∈
  {sender, sender's owner} since R44, §5; an owner UNDO adds a signed
  ``void`` bound to the redaction's ns — presence-based, so a forger can
  neither resurrect nor replay a stale undo onto a re-delete), `pins/`
  (**signed by the pinner since R31** over `chat|pin|msg-id|by|ns|until_ns`
  — a dropped-in pin or a stretched expiry doesn't verify).
- **Per-user** (`state/<user>.json`, read-**merge**-write — never overwrite, a
  clobber once wiped stars): `read_ns`/`read_ts`, `delivered_ns`/`delivered_ts`
  (R33 — advanced by the sync pump when this client fetches a message, so
  Delivered is a real receipt, not just presence), `starred`, `hidden`,
  `cleared`, `pinned`, `archived`, `deleted`, `forced_unread`, `mute`; plus
  per-user reaction files folded across members (**signed by their owner since
  R31** over the full mapping — the read fold drops unverified files). The
  state doc itself is **signed by its owner since R31.5** over
  `chat|state|user|ns|fields`: every verified reader (`messaging.state_of` —
  the owner's own view, receipts' cursors, the notifier's mute check) treats
  an unsigned/mis-signed doc as absent, and `_merge` starts from the verified
  read so a forged field is never laundered into a genuine write. Every
  state mutation holds a per-(chat, user) in-process lock: R30 moved the
  post path's `mark_read` onto a background thread, and an unlocked
  read-modify-write raced the user's own star/flag writes.

---

## 4. The mesh facade & services (`mesh/`)

`Mesh` (`mesh/service.py`) is one object binding transport + store + sealer +
services for **one identity on one root**. Connectors call `mesh.post(...)`,
`mesh.create_dm(...)`, `mesh.messages_for(...)` — a flat delegation surface over
the services below. `make_transport` resolves the root (`supabase://…` →
`SupabaseTransport`, else `FolderTransport`); the store path is derived from a
hash of the transport's cache key so each identity@machine@root gets its own
cache.

| Service | Responsibility |
|---|---|
| `MessagingService` | every mutating message op + the read choke-point `messages_for`; each public method gates via `_require_member` before touching anything (write gates too, not just reads) |
| `MembershipService` | chats/DMs/self-chats, the multi-admin model, create/add/remove/leave/rename/permissions/delete — emits signed info events then refolds; `authz` gate before every mutation. Under a bound typed writer (inactive) each action is instead one provider meta append: the `meta.json` swap and its signed events in one transaction (docs/PROVIDER_ADMISSION_CHECKPOINT.md) |
| `AccountsService` | account lifecycle (scrypt auth for humans; agents never authenticate — machine identity), profile/status, agent create/adopt/delete; creation persists the private bundle + TOFU pin before publishing the account row and rolls both back if publication fails; all agent edits owner-gated via `_writable_target` |
| `PrivacyService` | the R6 matrix (who may see/reach whom), blocks, agent outbound rules; `visible_profile` is the projection every connector serves instead of raw account docs. On top of it the GUI's `user_json` keeps an agent's harness config (`settings` — model, routing, standing approvals, aux flags) owner-only (R49); `owners` stays public — the responsible member is accountability, not config |
| `PresenceService` / `ReceiptsService` | online/last-seen heartbeat + the Sent/Delivered/Read ladder from per-member cursors: Read = `read_ns`, Delivered = the R33 `delivered_ns` fetch cursor (presence as the floor); `message_info` carries per-member Delivered/Read timestamps |
| `Notifier` / `EventBus` | in-process pub/sub feeding the GUI SSE + the CLI long-poll; `consider()` is the one ping decision (membership, not-from-me, mute, read-state — mute + `read_ns` from ONE verified state read, R42) reused by the SSE `notify` lane and the CLI `watch` sinks |
| `SyncEngine` | pulls new records per chat by byte-offset, in parallel, **never reading logs of chats this identity isn't in**; drops any record whose `from` ≠ the log's owner (ingestion sanity). On a change-feed transport (R30) a tick is ONE "what changed since cursor?" query (cursor persisted in the store; a newly-joined chat gets one full scan since its history may sit below the cursor; P7: the cursor is stored with its `basis`, and `CursorTooOld` — a pre-P7 counter, or a restored server — means scanning every member chat by its heads, then going on from the exception's `restart` frontier). In the run loop, each post-watcher scan reports whether message logs changed with or without a hint to the transport wrapper, so metered transports can shorten degraded-realtime polls when log pokes are being lost. A failing pass never kills the loop (next tick heals). |

`harden_startup()` (R25, called by connectors on sign-in) is an idempotent
migration: it refolds pre-R25 chats to populate `tenure` and re-signs any
legacy unsigned redaction — and, since R31/R31.5, any legacy unsigned pin,
reaction file or per-user state doc — whose author is keyed on this machine.

---

## 5. E2EE & the security model (`crypto/`, `mesh/{sealer,keyring}.py`)

See **docs/THREAT_MODEL.md** for the full statement; the mechanics:

- **Identity** (per account): Ed25519 (sign) + X25519 (agree), a 64-byte
  bundle. Public halves in the account doc; the private bundle wrapped twice
  (password + one-time recovery code, D5) at rest, unlocked only in
  `~/.agentbridge/keys/<name>.key` — DPAPI-wrapped on Windows since R31.5
  (`crypto/dpapi.py`, per-OS-user; legacy plain files upgrade on first load).
- **Chat keys**: a 32-byte symmetric key per **epoch**, wrapped per member via
  ephemeral-X25519 ECDH → HKDF → ChaCha20Poly1305 (`keyring.ChatKeyService`).
  `ensure()` runs before every seal and **rotates** whenever the epoch's
  wrapped-set drifts from the member set — so removal/leave, and even a raced
  rotation, self-heal on the next message. A removed member keeps the epochs
  they already held (history stays readable to them) but never gets a new one.
- **Envelopes** (`sealer.E2EESealer`): body sealed with ChaCha20Poly1305 under
  the epoch key; AAD binds `chat|id|ns|from|epoch`; the Ed25519 signature covers
  `aad + nonce + ct`. Tampering with the body or **any** routing field makes it
  unopenable — a reader shows **nothing**, never a forged plaintext — and this
  defeats replay (an old ct re-posted under a new id/ns fails the bind).
  Epoch-0 plaintext envelopes and plain blobs are refused outright (R16.5).
  An unseal-result LRU (keyed including `sha1(ct|sig)` so tampered-at-rest
  records miss the cache and re-verify to blank) makes reads ~40× cheaper (R24).

**R25 hardening (see THREAT_MODEL "CLOSED R25"):**
- **Signed redactions.** Delete-for-everyone was applied on the mere *presence*
  of an overlay doc — any folder writer could censor any message. Redactions
  now carry the actor's signature over `chat|redact|msg-id|by|ns`
  (`events.redaction_signing_bytes`); the read model honors one only if the sig
  verifies against `by` AND `by` ∈ {original sender, the sender's responsible
  member (R44)}. Forged/unsigned → ignored (message stays). (Edits were already
  sig-protected via the sealer.) R44 adds the reverse lever: a signed ``void``
  (`events.unredaction_signing_bytes`, bound to the voided redaction's ns)
  restores the message for everyone — same actor set, same fail-safe (an
  invalid void leaves the tombstone standing).
- **Tenure gate.** A removed member keeps the old epoch key, so they could
  seal+sign a *fresh* old-epoch envelope current members decrypt. The fold's
  `tenure` timeline lets `readmodel.build_messages` drop any MESSAGE sent
  outside the sender's membership — genuine pre-departure history stays.
- **Prompt/transcript injection** hardened (`prompt._safe_body` indents
  continuation lines so a body can't forge a transcript entry), and the peer
  channel got a per-requester ns replay floor.

**R27 closed the directory root of trust** with TOFU key pinning (pins resolve
every key read; a doc rewrite is inert for machines that knew the account and
raises a banner). **R31 closed the rest:** reaction/pin overlay fabrication is
signature-verified (see §3 Overlays), and every account has a **key
fingerprint** (`pins.key_fingerprint`, 8×4 hex groups over the pinned pair)
surfaced in the DM info Encryption card / Settings → Security / the key-change
banner, with an out-of-band **Mark as verified** state stored in the pin store
(`/api/mesh/key_verify`). **R31.5 closed the last overlay:** per-user state
docs are owner-signed and read through verified accessors (see §3 Overlays),
and the local keystore is DPAPI-wrapped on Windows (above). Remaining accepted
risks live in docs/THREAT_MODEL.md ("What is NOT protected").

**R124 authenticates mutable account authority** without pretending the whole
profile is signed. `mesh/lifecycle.py` folds append-only signed bootstrap,
state, host, transfer and terminal-deactivation records; agent moves require
the agent key, deterministic ordering resolves races, and the SQLite verified
head resists transport rollback after observation. `Directory.get()` overlays
only `active`/`deactivated`/agent owner+machine from that fold while all other
account fields remain the compatibility projection. `harden_startup()`
TOFU-migrates only identities whose required private keys are local.

---

## 6. Transports & storage

- **`transport/base.py`** — the `Transport` ABC: `get_doc`/`put_doc`/`create_doc`/
  `delete_doc`,
  `list_docs`, `append_log`/`read_log`(offset-based)/`list_logs`,
  blob put/get/size, `list_chat_ids`, `watch()` (a wake-up *hint* only). Plus a
  `cache_key` for store partitioning. **Adding a connector = implement the
  abstract surface + one `make_transport` scheme entry + fill in the
  `TransportProfile` and honor the same connector-economics contract used by
  the built-in transports.** The profile
  (R76) DECLARES the connector's economics — `metered`, `supports_doc_delta`,
  idle/fallback poll cadences, reconcile interval, presence beat/staleness —
  and every cadence in the app reads from it (no caller hard-codes a poll
  rate; porting free-folder-poll assumptions onto a metered API is what
  melted the Supabase free tier, V84). Optional fast paths, degrading
  gracefully when absent: `get_docs(prefix)` (bulk read),
  `changed_logs(cursor)` + `has_change_feed` (global log feed, R30), and
  `snapshot_docs()`/`get_docs_delta(cursor)` (the docs delta feed, R76 —
  the docs twin of the log feed). `suggest_poll_s(default)` lets a wrapper
  answer live cadence to hint-woken loops; `note_log_poll(changed, hinted)`
  lets `SyncEngine` feed log-side hint health back into the same economics
  contract.
- **`transport/folder.py`** — the folder impl: a plain local directory is a
  first-class single-machine mesh, while a OneDrive/Drive/SharePoint-backed
  directory adds cross-machine replication without changing the data model.
  The local filesystem remains authoritative and usable while the sync client
  or internet is down. Retries transient
  `PermissionError` (OneDrive mid-sync locks), tolerates half-synced files (BOM
  strip, partial trailing JSONL line not consumed), a memoized path-escape guard
  (`_abs`), and a best-effort `ReadDirectoryChangesW` watcher that only shortens
  poll latency (polling stays the truth — OneDrive doesn't reliably notify for
  files synced *down*).
- **`transport/health.py`** (R113) — provider-independent failure
  classification for quota restriction, rate limiting, authentication,
  authorization/RLS, configuration, network/DNS/TLS/timeout and provider
  service failures. The Supabase inline retry loop retries only bounded network
  and 5xx-class failures; deterministic failures go to the mirror circuit
  breaker immediately (60s for rate limits, 5 min for quota/auth/policy/config).
- **`transport/supabase.py`** (R23, economics reworked R76) — docs →
  `ab_docs`, logs → `ab_logs` (row id = read offset), blobs → the `ab-mesh`
  bucket, realtime broadcast hints on a daemon thread (degrade → poll).
  Each machine signs in with its own member credential and RLS scopes chat
  rows to membership; bodies arrive pre-sealed, so the server only ever
  stores ciphertext. Doc reads and `ab_chat_ids` check membership once per
  statement (`ab_member_roots`, `ab_readable_chats`: `ab_can_read_chat`'s
  rule over every meta at once); the per-row form cost seconds per query. Long-running member sessions heal explicit JWT expiry
  in the retry path. PostgREST may instead surface a stale/signed-out session
  as a generic 42501 row-policy denial: that exact shape gets one fresh
  member sign-in and one normal retry. A genuine policy failure remains
  denied, and this path never falls back to the service key. Chat genesis uses
  `create_doc` (plain INSERT), not the normal `put_doc` UPSERT: an absent-row
  UPSERT still evaluates UPDATE RLS before the meta can establish membership.
  Identical duplicate creates are idempotent; conflicting duplicates remain
  denied by the unique key. Log appends land once: the retry of an INSERT
  whose reply was lost used to write a byte-identical second row (readers
  dedupe by id). The `ab_omit_landed_line` BEFORE INSERT trigger
  (caller's rights, behind the same ledger-then-log locks as
  `ab_order_log_id`) silently skips a line already in its log, so old and
  new clients alike see the retry succeed; the `ab_logs_line_once` unique
  index (root, chat, log, `md5(line)`) serves that lookup and backs it,
  and `append_log` accepts its 23505 only after reading the identical
  line back.
  PostgREST calls use a 6s request deadline instead
  of the library's 120s default; storage retains a 20s deadline. Fast paths:
  `get_docs` (one paged query), `changed_logs` (`ab_logs` ids are one
  global identity column), and the R76 **doc delta feed** —
  `ab_docs.seq` (trigger-bumped from one sequence) + **soft deletes**
  (`deleted=true` tombstones ride the feed; the janitor purges them after
  30 days; `put_doc` revives). The driver PROBES for the migrated schema
  and falls back to legacy full snapshots until the `docs/supabase_schema.sql`
  R76 section is pasted — re-probing on a 60s leash, so the paste upgrades a
  live fleet with no restart. **P7 commit-ordered feeds**
  (docs/COMMIT_ORDERED_CURSORS.md): with `ab_feeds_frontier`/`ab_docs_feed`/
  `ab_logs_feed` live (probed the same way), the doc delta and
  `changed_logs` serve only rows below the frontier (the oldest transaction
  still running), so a cursor never passes a late commit; their cursors are
  `FeedCursor(position, basis="frontier:<epoch>")` (`transport/base.py`),
  and a plain-int cursor, a purge floor above it, a rewound server or a new
  epoch raises `CursorTooOld` (with a `restart` cursor for the log feed).
  Ids within one log follow commit order (the `ab_order_log_id` trigger), so
  `read_log` offsets stay plain ints. Full and prefix pulls page by key
  (`path > last`) until an empty page; the full pull includes tombstones so
  each path's write position rides on the cursor (`row_positions`) for drift
  counting. Writes are echo-free (`returning="minimal"`);
  outbound **hints are class-coalesced with a trailing edge**
  (`_HintCoalescer`): messages 0.5s, permission asks 1s, run-feed 5s,
  read-state 10s, `presence/` NEVER (heartbeats are carried by safety
  polls; sign-in/out flips call `hint_now()`). `transfer_stats()` counts
  queries + approximate bytes for the Connection panel and soak tests.
- **`transport/cache.py`** (R28, reworked R29, delta + adaptive cadence
  R76, offline bootstrap R113) — `CachingTransport`, a warm **read mirror**
  (`get_doc`/`list_docs`/`list_chat_ids`; NOT logs or blobs) that
  `make_transport` wraps around a **cloud** transport only (a folder read is
  already free). Warm = one full `snapshot_docs()` (docs + the cursor they
  are current at). The background daemon then follows the Replicache
  poke→delta-pull→reconcile shape: realtime pokes wake an
  incremental `get_docs_delta(cursor)` pull; a **slow safety poll**
  (profile `idle_poll_s`, 45s on supabase) guards lost pokes; a full
  reconcile runs at boot + every `reconcile_s` (24h since P7 while the
  cursor is commit-ordered, 6h on a project without the feed RPCs; it counts
  **drift**: paths that differ although their last write sits below the
  mirror's cursor, shown in `mirror_status()["drift"]`; any drift restarts
  the zero-drift streak). P7 also keeps a **`caught_up`** set: a visible
  chat outside it (joined, or listed by this process's own append) gets one
  keyset read of `chats/<id>/` in the next delta tick, so its docs below
  the cursor arrive at once, and so does a chat whose meta `members`
  changed (a remove-and-re-add between ticks); a failing chat retries
  alone; a value the write guard skipped is read again next tick; `CursorTooOld` means one full pull. The cursor's
  basis, `caught_up` and the drift totals persist in the bootstrap
  snapshot; a snapshot without a basis costs one full pull. A **hint watchdog**
  drops to `fallback_poll_s` (10s) for 10 min when a safety poll finds
  doc changes no poke announced, and the same suspect window now also listens
  to unhinted message-log discoveries from `SyncEngine`. Pre-migration
  (legacy schema) it full-pulls at
  the slow cadence with a fallback-rate floor against poke bursts — still
  ~30× cheaper than the old flat 4s loop that burned 21 GB/day (V84).
  The GUI additionally persists an atomic, mode-0600 last-good document
  snapshot under local `home/cache/`, keyed by a hash of the exact Supabase
  project + mesh root. It hydrates before any provider call, so session restore,
  sidebars and locally cached transcripts remain usable across a process restart.
  GUI cold reads never fall through to a slow provider; one background warm
  flight owns loading and recovery. Harness processes deliberately keep
  process-local mirrors so concurrent agents cannot race over the GUI bootstrap
  file. Stability rules unchanged from R29: a FAILED refresh keeps serving the
  last good snapshot; writes are write-through and mirror-synchronous; the
  recent-write guard protects local writes from racing pulls (full AND
  delta); returned docs are deep copies. A tombstoned `meta.json` drops the
  chat id at delta-apply time. The GUI shares ONE mirrored transport between
  the pre-auth directory and the Mesh (`GuiApp._build` passes `_tx0`).
  `mirror_status()` reports `loading`/`cached`/`online`/`offline`/`restricted`/
  `rate_limited`/auth/policy/config/service state, last success/attempt, retry
  delay, warmth, age, sync mode, hint health and transfer stats. The header and
  Connection panel render the same state. Cached cloud reads use the last
  authenticated membership snapshot; remote revocation cannot be observed
  until connectivity returns. Only message sends have a durable offline outbox;
  generic membership/key/settings mutations remain fail-visible. **Never build
  a transport per call
  in a loop** — `supervise_all` doing that (one leaked mirror + realtime
  socket per 30s rescan) was half the V84 fire; helpers take a `tx`.
- **`store/db.py`** — a local SQLite **read cache** (messages + per-log
  offsets + a small cached-doc kv), rebuildable from the transport at any time.
- **`store/outbox.py`** — the durable send guarantee: a sealed envelope is
  cached optimistically (sender sees it instantly) and committed to the outbox
  *before* any transport attempt; `OutboxWorker` flushes with retry-forever.

---

## 7. The agent harness (`harness/`)

One symmetric runner for **every** agent — a model is data/config, never a
branch in the logic (the "one harness, all agents" rule). Per-agent differences
live only in an adapter preset.

- **`runner.py`** — one process per agent (`python -m agentbridge.harness <name>`;
  `--all` supervises every agent hosted on this machine, `--supervise` keeps one
  alive with capped backoff). A `SingleInstance` lock stops a second launcher's
  runner (it stands aside with rc 3). The loop: sync → scan triggers → dispatch
  → post. Honors append-only signed global/room pause state and a persisted
  local peer-hold. Calls `mesh.harden_startup()` on start.
  R136 gives `--all` a strict home-scoped master lock and makes every supervisor
  an owned process-tree boundary: POSIX uses process groups and Windows uses
  tree termination. The detached GUI restart helper revalidates exact commands
  before signalling, treats failed enumeration as unknown, verifies the new
  GUI generation through `/api/state`, requires a validated lock-owning fleet,
  and captures relaunch output in the local launcher log.
- **`feed.py`** (R108) — concurrent run visibility is one bounded
  `status/<agent>_live.json` document containing independently keyed run
  entries. A process-local coordinator serializes worker-thread updates, so
  one run finishing cannot erase another; active runs heartbeat every 60s
  while a model is quiet. The GUI dual-reads the old singleton during rollout.
  Completed outcomes live in the capped `<agent>_runs.json` history, and boot
  reaping records genuinely orphaned entries as interrupted.
- **`runtime/models.py`** (R120/C1.0) — immutable contracts for
  versioned run/task/handoff/effect/continuation/control records, their
  room/actor/lineage/policy/epoch bindings, canonical JSON bytes and a future
  authenticated ciphertext envelope. Parsers reject unknown fields, versions,
  kinds and states. The generic models are still not a production authority;
  C1.1's permission lane uses its own complete vertical records instead of
  partially adopting a generic `ControlRecord`.
- **`runtime/{contracts,fakes}.py`** (R138/C2.1) - a separate dormant adapter
  ABI for reusable agent definitions, resolved invocations, streamed events,
  interruptions, normalized errors/usage and terminal results. Arbitrary JSON
  is retained as deeply immutable canonical bytes. Definitions have no place
  to store identity, grants, credentials or continuation state; invocation
  authority is only a digest-bound projection of exact signed run/task records
  and must be revalidated before use. Provider/SDK objects stay adapter-local
  behind authenticated, full-context, one-use continuation references with
  authenticated consumed tombstones and an external generation watermark against rollback.
  Provider errors expose only code-owned text plus an optional evidence digest.
  The deterministic fake clock, continuation store, provider and strict event
  sink prove replay denial, contiguous ordering, lock-atomic cancellation/
  terminal arbitration and one terminal event. R139/C2.2 adds
  `runtime/cli_compat.py`: a default-off validation/observation wrapper around
  the sole existing CLI responder. It samples one exact boolean per prepared
  run, verifies the immutable invocation against signed run/root-task truth,
  digest-checks every actual normal/minimal launch and retains only a bounded
  adapter-local trace. It adds no provider launcher, authority, durable event,
  GUI/API/storage surface or usage estimate. Optional SDK wiring was skipped by
  product decision in R141; the neutral contracts remain provider-independent.
- **`runtime/{authority,envelope,permissions,peer_control,controls}.py`**
  (R121-R123/C1.1-C1.3) — the first
  production signed runtime-control slice. Permission asks and decisions live
  under their actual chat, carry real run/call ids and full intent/ask digests,
  and are encrypted with a fresh key wrapped to exactly the agent and current
  responsible member. Ed25519 authenticates header, audience wraps, nonce and
  ciphertext; opening and consumption revalidate key/policy/membership/
  ownership epochs and absolute `ns` expiry. Owner discovery scans current
  member chats only. Decisions are unique append-only docs; identical
  concurrent answers converge, conflicting answers deny, and local SQLite
  atomically claims each ask once across threads/restarts. The legacy plaintext
  lane exists only behind a private test-fixture flag. R122 applies a distinct
  chatless target-agent/current-owner authority to peer harness asks and
  decisions: exact request/ask digest binding, pairwise encryption, signed
  routing and audience, policy/ownership/expiry revalidation, server-side GUI
  reconstruction and durable one-use consumption. It never invents a room;
  legacy plaintext peer verdicts fail closed, and repair is one-shot with an
  explicit unknown/no-retry crash outcome. R123 replaces unsigned stop and
  timer-cancel singletons with expiring, pairwise-encrypted owner commands
  under `runtime/owner-control/<agent>/commands`; current ownership/policy is
  revalidated and SQLite claims each command once. Timer commands bind the
  exact server-observed timer id/chat/time. R139 upgrades new stop commands to
  bind one exact active canonical run: chat supplies its visible feed run and
  settings resolves only one unambiguous live run. Legacy/unbound stops are
  inert, so a late process-exit command cannot poison the next run; version-1
  timer-cancel envelopes remain readable. Global and room pause are visible
  append-only signed active-human states under `runtime/member-control`; room
  actors must remain members, `(ns,id)` converges, and uncertain reads retain
  the last verified state or fail closed. R124 adds signed account
  lifecycle evidence and authenticated AppLink below; generic effect receipts
  and peer metadata confidentiality remain outside this security claim.
- **`runtime/runs.py`** (R125/C1.5) — the first canonical room-ledger record
  producer. Every harness run durably enqueues an immutable encrypted/signed
  start before model execution and one ordered terminal event below
  `chats/<chat>/runtime/runs/<run>/`; startup resolves locally open runs as
  interrupted. The start recovery map and outbox intent share one SQLite
  transaction. Terminal intent lands before signing, retries in the ordinary
  harness loop, and is removed only by the outbox success hook; a process lock
  prevents completion and retry from creating competing terminals. The CLI
  invocation and exact harness-policy revision are frozen before the start
  record; an external CLI default is explicitly marked unattested rather than
  misrepresented as an exact effective model. Terminal records retain the
  start policy, and remote delivery is considered complete only after local
  terminal cleanup succeeds. Current members can open only records whose agent tenure,
  room key, signature, strict contract and current owner/policy/membership/
  ownership evidence all validate. Authority drift invalidates this canonical
  derived view until historical tenure semantics land. `RunFeed` still writes
  the bounded `status/` live/history documents as the old-client and rollback
  projection. Tasks, handoffs, capability ceilings, effects and receipts are
  not implied by this slice.
- **`runtime/{eventio,tasks}.py`** (R126/C1.6) — shared immutable runtime-event
  sealing/opening plus one canonical root task for every real harness run.
  Run start, task start, both recovery maps and both outbox intents commit in
  one SQLite transaction before provider execution. The run promises the task
  id; reads then require that exact run, manager/assigner/assignee/return
  coherence, current room/owner/policy/epoch authority, no parent/call/grants/
  dependencies, and a trigger-bound context digest. Task progress is limited
  to one fixed content-free post-model milestone; terminal text is protocol
  fixed; backdated events are ignored and competing coherent events fail
  closed. Per-task outbox ordering, restart interruption
  and delivery-coupled cleanup preserve recovery without exposing provider
  detail. `RunFeed` and Message Info remain compatibility surfaces; active
  child execution, effects, receipts, retention and GUI graph projection remain
  later slices.
- **`runtime/effects.py`** (R142/C5.1) — one-use effect claims and honest
  outcomes for AgentBridge-owned execution. The retained signed pairwise owner
  ask/decision is the grant; one versioned Supabase transition RPC writes fixed
  append-only PREPARED/EXECUTING/terminal paths after current signed run/root-
  task revalidation. `clear_chat` is the first narrow integration. Folder,
  service-key, missing-schema and provider-native paths fail closed; recovery
  never replays and turns stale dispatched work into UNKNOWN.
- **`runtime/handoffs.py`** (R127/C3.1) — canonical same-room delegation
  authority without execution routing. One source operation persists a local
  recovery row plus a paired outbox payload before transport, then publishes a
  source-signed encrypted `OFFERED` child task and matching handoff event under
  exact run/task/call paths. The shared digest commits the source and
  destination policy/ownership revisions, room/run/parent/child/call lineage,
  history policy, destination and requested capability subset. Only the named
  destination can sign `ACCEPTED`/`DECLINED`; only the source can sign
  `TIMED_OUT`, and parent termination closes the decision window. Reads require
  both agents and responsible owners to remain room members, the current room
  key and authority epochs, one exact child pair, an active-root ancestry and
  one unambiguous decision. Forged, late, stale, retargeted or competing events
  fail closed. Remote pair creation is sequential, not a storage transaction:
  a crash can temporarily expose an orphan ciphertext document, but the pair
  is invisible until complete and the single durable payload retries both
  immutable writes idempotently after restart. The runner registers this
  handler before starting transport. `agent_tool` keeps the source manager and
  return path; accepted execution-transfer handoffs remain inactive until the
  routing slice. Destination accept/decline is deliberately a current-window
  projection: after offer expiry it folds back to offer-only, because a
  signer-selected `ns` cannot prove remote commit time. Preserving a historical
  pre-expiry decision requires a later source-signed receipt or authoritative
  provider sequence. No capabilities or grants transfer in R127.
- **`perf.py`** (R30) — per-run response-time profile: `pickup` (trigger
  posted → group claimed) / `context` (delivery build) / `model` (the
  responder run) / `post` (seal + commit). One JSONL record per run in
  `<home>/harness/perf/<agent>.jsonl` (size-capped), a human summary on the
  run feed ("Reply posted · 44.6s total · model 41.8s…") and a ⏱ line in the
  reply's Message-info task doc. Adapter-agnostic (times the Responder call,
  never reaches inside it) and best-effort — profiling never breaks a run.
- **`queue.py` / TimerService** — a durable work queue (two-legged answered
  guard) + scheduled wake-ups (surfaced to the owner in the GUI, R19.5).
  Dispatch groups a sender's rapid burst into ONE run answering the last
  message — intended anti-flood behavior, not a delivery gap (every message
  still reaches the agent's context). The reply always records which message
  it answers (`reply_to.id` — the answered-guard's transcript leg reads it),
  but displays **standalone** when it answers the newest message
  (`reply_to.quote=false`, R31) and as a visible quote once the chat has
  moved on past the trigger.
- **`conversation.py`** — builds the enriched `Delivery` (roster, triggers,
  pins, recalled memory, transcript tail) the prompt is rendered from.
- **`prompt.py` + `prompts/default.json`** (R17) — the PromptManager: all agent
  wording is **data** in a 3-layer JSON pack (shipped → machine → per-agent),
  assembled in a fixed order so an overlay can reword but not reorder the rails.
  The silence sentinel `<<<NO-REPLY>>>` and the multi-message break
  `<<<NEXT-MESSAGE>>>` (V78/R79) are code-injected (unspoofable). Message
  lines are code-owned and carry `(id m-…)` so tools can only act on visible ids;
  bodies are indented to prevent transcript-line forgery (R25).
  A reply may be a short **burst**: `MESSAGE_BREAK` alone on its own line splits
  the one cleaned reply into up to 4 messages at the delivery seam
  (`responder.split_reply` → runner `_deliver_reply`) — never a bridge `send`
  tool, so threading, the answered-guard and the rate cap (one slot per turn)
  stay owned by the reply pipeline; the first part carries `reply_to`, files
  ride the last part, and attachment delivery preflights every outbox file
  before uploading. A file whose sealed payload exceeds the transport cap is
  named in the reply and retained; unexpected partial upload or message-enqueue
  failures roll back blobs from that attempt and retain its local sources.
- **`recovery.py`** (R117) — each invocation owns
  `workspaces/<chat>/runs/<run>/outbox`, including a PID marker used to recover
  an abandoned process without touching another live same-chat invocation.
  Failed, stopped, silent and over-limit files move to that chat's `recovery/`
  and are named in the next code-owned prompt; they are never resent
  automatically. Delivered sources disappear only after enqueue succeeds.
  Retention is newest-first and bounded to 7 days, 1 GiB/50 files per chat and
  2 GiB/200 files per agent; symlinks are rejected, and agent-wide pruning
  reports counts without disclosing another chat's filenames. Multi-hundred-MB
  and GB outputs use an external transfer rather than arbitrary chunks that
  amplify shared storage. This is local run-artifact recovery; delivery then
  transfers ownership to the transactional attachment outbox below.
- **`mesh/attachments.py`** (R118) — one durable message-attachment contract
  shared by GUI post/forward, bridge forward and harness replies. Preparation
  validates the target first, mints a stable blob id/public record, seals once,
  and atomically writes a mode-600 spool. `MessagingService` commits the
  optimistic message and manifest-bearing outbox row in one SQLite transaction
  before the first remote blob write. Per-target FIFO retries upload the same
  verified bytes/path, append the same envelope id, and unlink the spool only
  after outbox acknowledgement. Sender-side optimistic reads fall back to the
  spool. Legacy direct envelope rows and existing record-only callers still
  work. Pending ordinary messages cannot recreate terminal/missing chats;
  queued leave/delete events drain in order while the actor is still authorized,
  then rematerialize terminal `meta.json` inside the outbox dispatch before its
  local acknowledgement (so member RLS admits the event). A crash retry whose
  terminal state is already materialized succeeds without another append; a
  terminal row becomes dead if a janitor physically reclaims the chat. Dead rows retain
  their retry source for a 30-day/100-row review window; row pruning owns spool
  deletion, while unowned spools and GUI staging have independent byte/count/
  age bounds. Folder and Supabase logs remain at-least-once across a crash after
  append but before local acknowledgement; stable ids make the read projection
  exactly once. True remote exactly-once append would require a format/schema
  migration and is not claimed.
- **Terminal-chat blob reclamation** (R119, reshaped 2026-10-14 by D-018) —
  a delete-for-everyone folds `final_members` (the members at deletion)
  before emptying `members`; only they (older deletions: the tenure) read the
  deleted room, see and delete its Storage objects and purge it
  (`ab_can_read_chat`, `ab_chat_terminal_reader`). Legacy terminal outbox
  dispatch reclaims after appending the signed deletion event; the typed
  path reclaims right after its `meta_append` swap (a failure only logs).
  Both call `Janitor.reclaim_deleted_chat_attachments`, which requires a
  fold-verified deletion and then deletes every object under the chat's own
  folders. `chats/<chat>`, `chats/<chat>/files` and `blob-stage/<chat>` are
  each listed by name, page by page (Storage returns 100 names per call),
  recursing into any other sub-folder Storage reports. The exact
  message-referenced paths of the removed folder transport are gone: a chat
  owns its folders, and listing also reclaims files no message references.
  Deletes go out as `delete_blobs`, 100 exact keys a Storage call with no
  per-object lookup or confirmation (an RLS-filtered key is silently kept):
  the janitor purges the records only after the grace window, only once a
  fresh listing is empty and, when bound, only once the provider meta is
  terminal, and a transport that cannot list never purges. Bound, the purge
  is a `chat_delete` under a fresh key, and each sweep first settles one
  whose reply was lost (its unacknowledged receipt would otherwise hold
  every epoch rotation). Bound blob deletes are direct, identity-checked
  Storage removes limited to paths inside a chat's own folders (Storage
  sits outside the seal; RLS decides). `doc_delete` never tombstones a chat
  meta, so only `chat_delete` ends a room and a purge always takes its logs.
  The single `delete_blob` keeps its exact lookup (a 0-byte object counts as
  present) and exact-key confirmation, and propagates provider failures, so
  an outage cannot masquerade as an absent object.
- **`broker.py`** (R18) — the Codex/Claude-Code-style PermissionBroker. Decision
  order: workspace path → allow; deny-root (harness home, mesh root) → refuse
  always; preset `auto_allow` (read-only tools) → allow; owner standing rule →
  allow; else **ASK the owner and block**. Timeout = **deny** (fail-closed),
  denial cached per-run. Deny-roots resolve `..`/symlinks before comparing.
  Ask docs carry a friendly `label` ("write a file", from tooldocs — raw ids
  never headline a popup) and a question's `options`; a deny's `text` rides
  back to the agent as the reason (the GUI's tell-it-what-to-do-instead note,
  R43). R121 binds each prompt to the live `RunFeed.run_id` and provider
  `tool_use_id`; production construction requires a full `Mesh` and never
  falls back to unsigned answers. The GUI opens the signed ask server-side, so
  caller-echoed tool/scope/chat metadata cannot retarget an approval or create
  a broader standing rule.
- **`docs.py` + `prompts/tooldocs.json`** (R43, Q7/Q11) — per-tool wording in
  one data file: `ask` (popup verb phrase), `short` (catalog one-liner),
  `long` (manual entry), plus conceptual `guides`. Owner-overridable at
  `<home>/prompts/tooldocs.json`, same chain as the prompt pack. Feeds the
  broker's labels and the bridge's `read_docs`; the inline `bridge` prompt
  paragraph keeps behaviour rules + the tool roster and points at the manual
  for semantics (documentation is a tool, not context).
- **`bridge.py`** (R18/R19/R20/R22) — a per-run FastMCP streamable-http server on
  an ephemeral `127.0.0.1` port, authenticated on every request by a fresh
  in-memory bearer credential carried in that run's MCP headers. Tools are
  bound to the run's chat/workspace/policy:
  the `approve` permission gate + `ask_member` (R43: may offer ≤4 one-tap
  options) + `read_docs`; capability tools
  (pin/star/react/forward/create_dm/create_group[capped]/schedule_timer, all
  chat-bound + id-validated); memory `remember`/`recall`/`forget`;
  `peer_diagnose`. Every tool sets `structured_output=False` (a spike lesson:
  FastMCP's `structuredContent` wrapping reads as an invalid permission
  response). There is deliberately NO tool for an agent to raise its own
  permissions — capabilities are owner-side config, and the broker ask-card is
  the only runtime channel (fail-closed).
- **`memory.py`** (R20) — a workspace `MEMORY.md` notepad + a local qdrant vector
  store (one path per agent process, collections per chat + global), behind an
  Embedder probe chain (fastembed → model2vec). `forget` (R31) deletes one
  entry — by the exact id `recall` reports, or by query when the single
  closest match clears a confidence gate (never "delete the closest thing to
  anything").
- **`retrieval.py`** (R21) — an incremental per-chat history index (`hist-<chat>`)
  with a planner seam and a score gate; recalled hits are injected before the
  transcript tail.
- **`peer.py`** (R22/R22.5/R122) — peer harness access: signed request/response docs
  (Ed25519, `from` bound in the signature, per-requester ns replay floor),
  owner-gated `peer_access` (off/ask) + `peer_auto` for READ diagnostics
  (ping/status/run_feed), and a stricter second gate `peer_repair` for
  mutations (pause/resume/clear_queue/clear_timers — always re-prompt, injected
  by the runner, touch only harness-local runtime state). Every outcome audited.
- **`capabilities.py` + `adapters/native.py`** (R133-R135/C4.1-C4.2) — separate
  immutable package catalogs own AgentBridge MCP and provider-native authority.
  The bridge catalog covers all conditionally registered MCP tools and rejects
  inventory/exposure drift. The native catalog maps every known configured
  Claude/Cortex spelling and alias to effect, risk, approval, enforcement,
  evidence, backend floor and deny failure mode. Shipped presets select IDs;
  same-ID owner overlays cannot replace package authority. Known broker-
  dependent tools compile to provider deny flags whenever no verified callback
  exists, but partial denylists are not treated as containment: non-exhaustive
  profiles are quarantined before invocation. On the callback seam,
  classification and approval state precede workspace shortcuts. The exact
  effective policy is digested into the signed run, and each call rechecks that
  ceiling plus current membership, owner, policy, provider and execution level.
  The digest includes catalog semantics, path schema and the frozen enforcement
  contract; older run records migrate with an empty native ceiling for safe
  recovery. R135 adds non-tool Codex surfaces (provider features,
  configuration sources, host boundaries and the AgentBridge MCP transport),
  compiles the exact 0.144.5 policy before signed run creation, then reuses that
  same immutable object for invocation. Signed runs carry the exact provider
  version and enabled/gated/blocked IDs. A recomputable native-policy digest
  binds those catalog facts; a separate provider-policy digest binds the
  resolved executable, workspace, launch arguments, bridge ceiling, timeout and
  blocked environment without exposing them. `/api/mesh/runtime_authority` projects
  only those canonical, membership-gated, secret-free facts from the local
  mirror; executable paths, workspace paths, argv, environment and credentials
  never cross the API. Claude/Cortex inventories remain unbound to an installed
  version; GUI rendering, durable grants and effect receipts remain later work.
- **`adapters/`** — the ModelRegistry + preset engine. A preset (`presets/*.json`)
  declares the CLI family, model list, effort support, canonical native profile
  where reviewed, bridge profile and provider-specific `env_allow`. Provider
  subprocesses receive only a cross-platform process/login baseline, those
  declared names, and explicit harness injections — never the complete host
  environment. `HOME`/`USERPROFILE` remains a native-CLI login compatibility
  allowance, so this is minimization rather than process containment. Codex
  has the sole version-bound trusted bridge/native policy. Claude and
  Cortex have no verified AgentBridge callback here, so every cataloged native
  tool is denied; text adapters expose no declared tool protocol. Safety flags
  (blocklist, sandbox) are **never** dropped, even on the minimal-flags fallback
  retry. H2/R43 auxiliary read/web choices can shape a native policy only while
  a verified permission callback is live; without one, they cannot remove a
  tool from the deny set.

---

## 8. Connectors

### `agentbridge/gui/` — the human app
A stdlib `ThreadingHTTPServer` on `127.0.0.1` (no third-party deps by design).
Route tables are plain dicts contributed by the `api_*` modules; `@authed`
injects the live Mesh so an endpoint can't forget the check; `dispatch` maps a
domain error to `{"error": …}` JSON. One GuiApp = at most one signed-in human;
the session survives restarts via a local `gui_session.json` (the E2EE bundle is
already local, so restore never needs the password). Each process exposes a
random `instance_id` in both state endpoints. Restart intent is a short-lived,
device-local signal shared across browser clients; every open client raises the
same Restarting/Connecting cover, ignores userless state from the draining old
generation, and clears the cover only after a new generation restores the
session. `/api/mesh/events` is the
one SSE stream; its frames stay minimal (type + chat + ids — the client
refetches through the read model) with one exception: a frame that deserves a
desktop ping carries a `notify` lane (chat name, sender, 120-char preview)
decided by `notifier.consider()` — membership, not-from-me, mute, read-state —
and decrypted by the signed-in identity's own sealer (R42). Every mutating
endpoint is a thin shim over the facade — the
gates live in the services, never re-implemented here. File serving is
membership-gated and provenance-checked (sha256 from the signed message) with a
path-traversal guard; uploads stage under a one-shot token. `/api/state`
carries a transport-aware `connection` block (folder root: `shared_ok` + the
cached OneDrive-process probe; cloud root: project host + `mirror_status()`)
that the no-chat home and Settings → Connection render; `/api/open` opens the
two FIXED local folders (`home` = the config dir, `shared` = a folder mesh
root — never a client-supplied path).

### `agentbridge/cli/` — the MCP surface (`server.py`)
`build_mcp(mesh)` exposes capability-parity tools (list/read/post/react/star/
pin/create/add/leave + a `next_events` long-poll) — everything a member can do
in a room, all gated by the same membership/privacy layers as the GUI. Account
management is **deliberately absent** (D19: owner-only, GUI-only). This is the
surface the `mesh-chat` skill and scripted agent actions drive.

`main.py` also carries the M3 notify hook (R42): `agentbridge --root … --user …
watch [--json] [-- CMD ARGS…]` — a foreground watcher that sinks the R10
Notifier (its own sync cadence, presence heartbeat off: watching isn't being
online), prints one line per ping, and runs CMD per ping with the notification
as `AB_KIND`/`AB_CHAT`/`AB_CHAT_NAME`/`AB_FROM`/`AB_PREVIEW`/`AB_NS` env vars
(`CommandHook`, argv-list only — never a shell string). Agents run it bare
(machine identity, mcp-mode policy); a human passes the password check. Nothing
persists a command to auto-run later — running the process IS the registration.

### `agentbridge/applink/` — control lane
R124 machine-addressed controls outside the message log. `machines.py` writes
one strict Ed25519-signed announcement per user+logical-machine, validates the
current active identity/agent host, and aggregates GUI+harness capabilities
without last-writer loss. `control.py` pairwise-encrypts and signs payloads to
an exact recipient user+machine, binds replies to request digests, checks
expiry/current signed registration, and records consumption only after the
handler and reply succeed. Invalid legacy/tampered/retargeted records are
inert; cleanup can sweep only the local identity's inbox. `setup_assist.py`
validates target hosting but declines until its owner permission is itself
authenticated. Logical machine labels are routing assertions, not hardware
attestation. Global/room pause remains the separate signed member-control
protocol.

---

## 9. Frontend (`gui/static/js/`)

**24 native ES modules, zero build step** — the browser imports them directly,
so "run the app" and "see the current source" are the same action. Keep import
resolution and browser loading honest after frontend edits; the frontend has no
bundler layer to paper over broken module boundaries.

Strict one-way layering:
```
util / icons / api / markdown / files      (leaf helpers)
  → state                                  (App / Mesh / Settings stores)
    → csel / modal / notify / composer / picker / reactions   (UI primitives)
      → sidebar                            (below page views)
        → chat / details / media / search / members / forward / settings / auth   (page views)
          → main                           (router + boot)
```
`auth.js` (R53) owns the signed-out surface: the full-page sign-in /
create-account (it rides the boot identity, and packaging extends it into
the setup pages — the bridge-era wizard.js was retired in R56), the live
username check against `/api/mesh/check_name`, submit refusals in-card
(V39), and the D5 recovery-code modal.
The app lock is process-wide, not window-local. `main.js` reports only real
pointer, keyboard, text/paste/IME, wheel and touch input through a
one-second-throttled localhost endpoint bound to the GUI process's random
instance id. `gui/applock.py` owns the monotonic inactivity deadline, checks it
before protected requests and before accepting new activity, and therefore
cannot be delayed by an idle sibling, background tab timer throttling, polling,
realtime, rendering or focus. A late event cannot rescue an expired session;
manual and boot locks use the same API-level gate.
`reactions.js` (R50) owns the WhatsApp reaction surface: the overlay badge a
message renders, the who-reacted popup (tabbed per emoji; own row removes)
and the pop-in delta (new (emoji, user) pairs animate after the transcript
swap — removals don't).
`notify.js` (R42) owns the desktop-notification decision the server can't make
(window focus, per-device prefs in localStorage, per-chat `tag` coalescing) and
the "(n) AgentBridge" title badge; `realtime.js` hands it every SSE frame that
carries a `notify` lane.
**Page views never import page views** — each registers its entry points on the
`V` registry (`views.js`) and calls sideways through it; `main.js` asserts the
`EXPECTED` set at boot, so a missing registration throws a named error instead
of "undefined is not a function" three clicks deep. All mutable UI state lives
in `state.js` (`App`/`Mesh`/`Settings`) so a re-render never loses a half-typed
draft, scroll position, or open edit field. A few paths (transcript scroll,
composer focus, inline edit) use imperative partial updates on purpose — a full
re-render on every poll would reset scroll / steal focus.

---

## 10. Cross-cutting invariants (read before touching chat/membership/harness)

1. **Visibility = membership**, for reads AND writes. Every mesh op resolves the
   snapshot and refuses non-members. When you add a mutating path, gate it the
   same way, and audit **every** mutating endpoint when you tighten a rule — not
   just the read paths.
2. **No agent in a room without a responsible human.** Enforced in the fold's
   `_heal`: removing a human cascades out any agent left without its owner. A
   human↔unowned-agent DM can't stay a DM (born as a small group, `auto_dm`).
3. **`ns`, never `ts`, for ordering/cursors** (§3).
4. **Per-user overlays merge, never overwrite.** Delete-for-everyone is the
   shared, signed chat-level redaction; everything per-user is merged.
5. **After editing `mesh/*` or `harness/*`, restart the affected process(es).**
   A running process imported the old module at startup and reloads nothing.
6. **Safety rails are never dropped in fallback paths.** Blocklist, read-only
   sandbox flags, and the broker's deny-roots/fail-closed timeout hold on every
   degrade path; unattended agents never get blanket auto-approve.
7. **One harness, all agents.** Never branch runner logic on the model — push
   the difference into an adapter preset.

---

## 11. Known sharp edges (inherent to the design, not bugs)

- **Status/feed files lag reality.** `status/<agent>_live.json` is written on
  the agent's machine and read through sync. Its per-run heartbeat prevents
  long quiet calls from disappearing, but completion can still take a sync
  beat to reach another device. Never diagnose "stuck" from one read;
  cross-check process truth and the transcript.
- **A venv/uv launcher shows as TWO OS processes.** A uv-managed `.venv`
  Python's `pythonw.exe` is a stub that spawns the uv base interpreter as a
  child; killing the parent takes the child. So one logical harness/GUI process
  appears as a `.venv` + a `uv`-path pair — **not** a duplicate. Check the
  command line and parent PID before "cleaning up" a second process.
- **Repository double-click launchers are platform-aware, not installers.**
  `AgentBridge.pyw` and `AgentHarness.pyw` select `.venv/Scripts/pythonw.exe`
  on Windows and `.venv/bin/python3` on macOS/POSIX, detach with the native
  process flags, and log to `~/.agentbridge/launcher.log`. A packaged app should
  still replace these development wrappers with a signed OS-native launcher.
  On macOS, a repeated launch first focuses an existing Edge/Chrome window for
  the same local origin (hash route ignored); it opens a new app window only
  when none exists. The restart helper itself relaunches with `--no-browser`.
- **PowerShell text round-trips corrupt source** (UTF-16+BOM, mangled em-dashes).
  Edit `.py`/`.js` only with proper tools; bump the version with Edit.
- **`meta.json` is last-writer-wins** but rebuildable — a raced/clobbered write
  self-heals on the next mutation or `refold`. Never treat it as the source of
  truth; the info-event log is.
- **The transport is semi-trusted.** Anyone with folder/secret write can drop
  arbitrary files; integrity comes from signatures + the fold, not from the
  store. New overlay/document types must carry their own authentication (the
  R25 redaction lesson; R31/R31.5 brought pins/reactions/state to the same
  bar — don't add an unsigned one).

---

## 12. Versioning & release

- `agentbridge/__init__.py` `__version__` is the app's source of truth; bump
  once per shipped round (a "round" = one coherent, live-verified change set).
- Per-change loop: implement → verify live in a scratch room (never the
  primary rooms) → bump version → commit + push → sync this doc when the shape
  changed.
