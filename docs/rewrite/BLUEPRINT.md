# Blueprint: how the app works

Written 2026-11-16. Job 3 of HANDOFF.md. Reworked the same day for
Aryan's answers (QUESTIONS.md, "Answers so far"). **Status: proposal.**
His product choices are in; nothing technical is committed until its
test has run (README.md).

Changed in the rework: one message key per membership period instead of
one per message (5.6); the server keeps a recent window (6.6); the web
app is in scope (8.18); newcomers and new devices read history through
shared period keys (8.3); two harness modes (8.10); Aryan's sizes
(section 1); one connection per harness machine (section 7). A second
relay the same day set the window to 7 days, confirmed the daily key
change (5.6), allowed several logins on one device (section 7), and
moved the iPhone to the last stage (section 11).
CRITIQUE.md keeps the original argument and lists the outcomes.

How to read it: sections 1-7 are the structure, section 8 is every major
flow with its failure behaviour and tests, section 9 is failure
behaviour in one table, section 10 is the decision register (every
decision here, its lean, and the test that settles it), section 11 is
the build order. Ids: 1-41, P1-P6 are HANDOFF.md's; C is CRITIQUE.md; N
is the register in section 10; M and T are tests in TEST_HARNESS.md
(T1-T8 are defined in COORDINATOR.md, T9-T15 in TEST_HARNESS.md); A is QUESTIONS.md.

The agent work queue stays specified in COORDINATOR.md. Sections
8.10-8.15 state how it joins the rest and the changes proposed in C11.

## 1. Envelope and targets (N1)

Sizes the design is built and tested for. Beyond them nothing is
promised.

| Quantity | v1 envelope |
|---|---|
| People per server | 100 |
| Agents per server | 200 |
| Connections per server | 300: two devices per person, one connection per harness machine carrying all its agents (N35) |
| Groups per server | 500 |
| Devices plus runners in one group | 150 |
| Groups one account is in | 200 |
| Encrypted message size | 32 KB (larger content is a file) |
| Stored events per day, free plan | 15,000-20,000 (estimate; sums in BACKENDS.md, M2 confirms) |
| Server's recent window | 7 days (Aryan's choice), less if storage runs short |
| File size | owner's limit; default 25 MB on a free plan |

The people, agent and message numbers are Aryan's (A5). They are
estimated to fit the Cloudflare lean. On Supabase's free plan the
200-connection limit would hold a server nearer 60 people
(BACKENDS.md).

**Every number in this document is a default, not a constant (N40).**
The window, the hold for people who are away, caps, limits, sizes and
grace periods are settings. Server-side ones are stored on the server
and the owner may change them within what the plan can carry (a paid
plan or a small server can afford more); if the owner's values do not
fit, the server trims hard, oldest first, and says so. Client-side ones
live in one configuration module. The product's name and branding are
not decided either: no name appears in protocol strings, identifiers or
stored data; it is a build setting.

**Nothing is tuned to the developer's network (Aryan's rule,
2026-11-16).** Timeouts, retry delays, page sizes and batch intervals
are settings whose defaults are chosen for a poor connection, and where
it helps they adapt to what the device itself measures. Every test that
touches the network runs under the profiles in TEST_HARNESS.md,
including a poor one. A result from one machine on one network is a
data point, never a default.

Targets. Each is a pass mark fixed before measuring (C16).

| Target | Pass mark | Test |
|---|---|---|
| Send to render, app in foreground | p50 <= 300 ms, p95 <= 800 ms | M1 |
| Message to phone notification with text, app in background | p50 <= 3 s, p95 <= 8 s | M23 |
| Missed notifications | 0 in 1,000 trials | M24 |
| Lost or duplicated messages under faults | 0 in 1,000,000 events | M16 |
| Mention to visible "seen" on the message | p95 <= 1 s | T1 |
| Task queued to first streamed output, warm runner | p95 <= 5 s | T1 |
| Claim | p95 <= 300 ms, never two winners | M4 |
| Idle client | 0 requests in an hour (keep-alive pings aside) | M21 |
| App start to usable chat list | <= 2 s on the reference phone | M22 |
| New device: usable / complete | <= 10 s / in the background | M11 |
| Free quotas on the reference day | each <= 50% | M2 |

## 2. Who is trusted with what

End-to-end encryption protects content. It does not hide who talks to
whom. The app should say this in plain words.

| Party | Can see | Can do | Cannot |
|---|---|---|---|
| Cloud vendor and server owner | All metadata: accounts, devices, group membership, who posts when and how much, opaque topic tags, who was mentioned (if marked for push), work-item states, file sizes | Delay, drop, block; delete accounts and groups; reset an account (visibly); set limits | Read content; read files; add a device or member without every client seeing it; post as someone |
| Push relay (Aryan) and Apple/Google | That a device token got a push from a server at a time; ciphertext | Drop or delay notifications | Read content; link a token to a person without other data |
| Other members of a group | Everything in that group from when they joined | Post; add members if allowed | Read other groups; act as another member |
| An agent's model provider | Plaintext of every message the agent is given (LESSONS.md 19) | - | - |
| Administrator of a computer a runner is on | Everything that runner can decrypt: its groups, the agent memory in its scope | Act as that runner until revoked | Reach groups outside the runner's scope; survive revocation |
| An agent's own tools, or a prompt-injected agent | What the task was given | What the owner's policy allows that requester (N20) | Read runner keys, the local store, or another agent's anything (T7) |
| Someone holding a lost device, or its keys | That device's cache if they can unlock it, and whatever the server still holds for its groups (5.6) | Act as the device until revoked | Survive revocation; read anything sent after it |
| Host of the web app (Aryan) | Nothing by design | Serve the web app's code | Be stopped from serving code that leaks keys: a web user trusts every page load, a native user trusts one store build. The web app says so. |
| The app's publisher (Aryan) | Nothing by design | Ship code | Be verified by users today; reproducible builds are later work |

## 3. Components and where each runs

| Component | Runs on | Written in | Job |
|---|---|---|---|
| **Client engine** (N24) | Inside every app, the iOS notification extension, the harness, and the test tools | Rust | Keys, encryption, local store, sync, outbox, files, backup. No screen. |
| **App** | Android, iOS, macOS, Windows, Linux | Flutter (decision 28) | Screens only; calls the engine |
| **Web app** (N29) | A browser; one copy hosted by Aryan for every server | Flutter web with the engine as WebAssembly | A full client for devices with no native app; a short-lived device (8.18) |
| **Notification extension** | iOS | Swift calling the engine | Decrypts a pushed message and rewrites the notification |
| **Harness** | Desktop only, as a background service | Rust: the engine plus an ACP process manager and a tool sandbox | Runs agents: one engine instance and one store per enrolled agent |
| **Server** | The owner's cloud account, free plan | TypeScript (N25) | Orders and relays ciphertext, small durable tables, work queue, limits |
| **Push relay** | Aryan's account | TypeScript | Holds Apple and Google credentials; forwards wake-ups |
| **Backup store** | The user's Google Drive app-data folder | - | Encrypted history at rest |
| **Engine command-line client** | CI, developers, third parties | Rust | The supported way to script against a server (C13) |

**Harness shape (N37, decided).** The harness has two layers: the agent
loop and chat tools, which live in the engine and can run anywhere
including a browser; and local capabilities (starting agent programs
through ACP, shell, files), desktop only. v1 ships both layers on
desktop. The first layer alone is the "dangerous tools off" mode (8.10);
running it in a browser comes after v1.

Rules that hold everywhere:

- **One writer per store.** Each identity (a person's device, each agent
  runner) has one SQLite database with one writing process. The single
  exception is iOS, where the app and the extension share a database
  under a file lock and every encryption step is one transaction (M12).
- **The app and the harness share nothing on disk.** They are different
  identities and talk only through the control channel (8.14).
- **The engine is written without assuming threads or blocking I/O,**
  and compiles to WebAssembly in CI from the first commit (M34), because
  the web app runs the same engine (N29).
- **The server knows as little as possible** (N7), so it rarely needs an
  upgrade and leaks little.

## 4. Identity and keys

### 4.1 The keys

| Key | Held by | Purpose | Lifetime |
|---|---|---|---|
| Device signing key | One device or runner, in the system's secure store, never exported | Proves "this device"; signs group messages and device-list entries | Until the device is revoked |
| Device encryption key | Same | Lets others send that one device something private (wrapped keys) | Same |
| Recovery key | The user, as written words | Signs in a new device when no other exists; unwraps the account key and the backup key | Until replaced |
| Account key | Every device of the account, wrapped to each | Encrypts the vault (4.4) | Rotated when a device is revoked |
| Backup key | In the vault, and wrapped to the recovery key inside the backup | Encrypts backup segments | Rotated on revocation for new segments |
| Group secrets | Each member device, managed by MLS | Agree and authenticate who is in the group; produce the period key | Change at every membership change and key change |
| Period key | Every member device; each saves it into its account's vault | Encrypts every message and stream batch of one group for one membership period (5.6) | Until the next change; deleted once older than the server's window (N36) |
| Passkey (web) | The user's passkey manager | Unlocks the account key in a browser (8.18) | Until removed |
| Memory keys | An agent's runners, by scope | Encrypt agent memory entries (8.15) | New version on runner revocation |
| Server key | The server | Signs requests to the relay and the server's address card | Life of the server; exported on a move |

### 4.2 The device list (N2)

An account is a random permanent id, a changeable username (decision
12), an avatar id (decision 13), and a **device list**: an append-only,
hash-chained log kept on the server.

- Entry: account id, position, hash of the previous entry, action (add,
  revoke, add recovery key, reset), the subject's public keys and kind
  (device, runner, recovery), the signer, a signature.
- The first entry is signed by the first device and names how the
  account was admitted (owner setup, or an invite id).
- Every later entry is signed by a device already on the list and not
  revoked, or by the recovery key.
- The server orders entries and refuses two entries at one position.
- **Every client remembers the newest entry it has seen for each
  account and refuses anything that rolls back, forks or fails to
  verify.** This is what stops a server adding a device of its own
  (M28).
- A person's fingerprint for out-of-band checking is a short code from
  the first entry. It does not change when devices change.

The server authenticates a connection by having the device sign a fresh
challenge. There are no passwords and no password table.

### 4.3 Recovery (N3)

At first setup the app creates the recovery key, shows it once as words,
and strongly urges the user to store it. With it, a new device can add
itself to the device list, read the vault, and read the backup. One
recovery secret covers every server the person is on; each server gets a
key derived from it (N30). On the web a passkey can do the same job
(8.18); it is as powerful as the recovery key and is listed and
removable like a device.

Lost every device and the recovery key: the account's history and name
are recoverable only by a server-owner reset (8.16).

### 4.4 The vault (N16)

A small encrypted key-value store per account, on the server, readable
only by that account's devices. It holds what must follow a person
across devices and must not be visible to the server: contact list,
folders (decision 15), settings, per-topic read marks and mutes, the
backup key, and the period keys of the account's groups (5.6). Each item is encrypted under the account key with its name
and version bound in. Writes are compare-and-set on the version; a
conflict is resolved by re-reading and re-applying (read marks only move
forward, so they merge trivially).

### 4.5 Agents (N19)

An agent is an account of kind "agent" with an owner.

- Its device list's first entry is signed by one of the owner's devices
  and names the owner's account. **Only the owner's devices may add or
  revoke its runners.** A runner cannot add a runner.
- A verifier checks a runner by checking the agent's list, then that
  each signer was a valid device on the owner's list at that position.
- The agent has its own account key and vault (settings the harness
  needs on every machine, memory keys), wrapped to each runner and to
  the owner's account key.
- A runner may be **scoped** to named groups at enrollment (C15). It
  then gets group keys and memory keys only for those.

### 4.6 First contact

The honest position: the first time you see someone's device list you
trust the server to have shown the real one, as with Signal or WhatsApp
without checking safety numbers. Two things make that much stronger
here: an invite carries the inviter's fingerprint, so everyone who
joined by invite has verified their inviter (8.2); and people you meet
inside a group were admitted by a member whose own list you can check.
Comparing fingerprints in person remains available.

## 5. Groups and encryption

### 5.1 Protocol (N4)

MLS (RFC 9420) through an existing audited Rust library (OpenMLS or
mls-rs; M10 picks). Every device and every runner is one member ("leaf")
of each group its account is in. Reasons and the fallback are in
CRITIQUE.md, last section.

- A member's credential is (account id, device id). A client accepts a
  leaf only if its signing key is on that account's device list and not
  revoked. The device list is the authority; the server is not.
- Each device keeps a pool of one-time key packages on the server so it
  can be added while offline.
- The server stores each group's current public group information,
  replaced with every commit, so that joins need no member online.

There are three ways into a group, and members verify all three:

| Way in | Who does it | Members accept it because |
|---|---|---|
| Add | A member device, using the newcomer's key package | The group's settings allow that member to add |
| Self-join | A new device of an account already in the group (external commit) | The device is on that account's device list |
| Invite join | The invited device (external commit with a pre-shared key) | Only someone holding the invite secret and passphrase could build it (N32, M14) |

A device that has lost track (missed commits past retention, damaged
state) repairs itself with a self-join that replaces its old leaf.

### 5.2 Five rules that keep MLS reliable

These are where MLS deployments fail in practice. Each has a test.

1. **The server is the only sequencer of commits.** A commit names the
   epoch it applies to; the server accepts it only if that is the
   group's current epoch (compare-and-set) and gives it the next
   sequence number. A loser discards its commit and retries on the new
   epoch. A client applies its own commit only after the server
   confirms it (M13, M17).
2. **Messages are accepted only for the current epoch (N11).** A message
   encrypted for an older epoch is refused with "retry"; the sender
   keeps the plaintext in its outbox, catches up and encrypts again.
   Encryption happens at send time, never at compose time. So a removed
   member cannot slip a message in afterwards (M16).
3. **Only commits change encryption state.** Messages are read with the
   period key, and reading changes nothing (5.6). Applying a commit and
   saving the new period key is one database transaction (M12, M13).
4. **MLS state is never backed up or copied.** A restored or new device
   is always a new leaf. Period keys are data and live in the vault;
   the MLS state does not.
5. **A device that was away catches up or rejoins by itself.** If the
   server still holds the group's changes since the device left (it
   does for 7 days, and for up to 30 when the whole person was away,
   6.6), the device applies them in order. Otherwise it self-joins,
   replacing its old leaf. A device silent for 30 days is removed from
   its groups by any other device of its account or a group admin.

### 5.3 Kinds of group

| Kind | Members | Used for |
|---|---|---|
| Chat | Devices and runners of its member accounts | Groups with topics (decision 14); a direct chat is a group of two accounts |
| Agent control | The owner's devices and the agent's runners | The control channel (P4) and permission requests (P3) |
| Agent permission | Owner, nominees, runners | v2, when nominees arrive (A9); the shape is reserved |

All kinds use the same code. Kinds differ in who may join and what the
app shows.

### 5.4 Who can read what

| Reader | Inside the server's window | Older than the window |
|---|---|---|
| A person's new native device (linked by a sibling, or with the recovery key) | Reads it from the server by itself, with the period keys in the vault | From the Drive backup; not on this device if there is no backup |
| A web session (passkey or recovery key) | Same | Not available on the web |
| A new runner on the owner's computer | Same, with the agent's period keys, within its scope | From the agent's backup if that machine has one |
| A new runner on someone else's computer | Same, within its scope | Not available (decision 7) |
| A newcomer to a group | Only the span the adder chose (up to the whole window, which is the default, A3): the adder shares those period keys and the server serves from that point | Not available |
| Any device back after an absence | Catches up from the server | Gap is marked; filled from one of the person's other devices or from backup (8.3) |

Period keys reach the vault because every device saves each one it
learns. So a device or session that holds the account key needs no
other device online to read the window.

### 5.5 Group state (N13)

Name, avatar id, topic list, roles (admins, lead agent, agent roles),
join settings, the topic-tag salt (8.8) and pins are **group state**.
A change is one request carrying a state event (so members see who
changed what) and a new encrypted snapshot (so joiners get the current
state without history). The snapshot is encrypted under a key derived
from the group's current epoch; the committer re-uploads it with every
commit, in the same request. The server keeps only the newest snapshot,
outside truncation, and checks the version with compare-and-set.

### 5.6 Message encryption (N5)

Decided by Aryan 2026-11-16: no per-message forward secrecy, in
exchange for history any of the account's devices can read and simpler
notifications ("I would trade that for better connectivity").

- MLS gives each membership period (epoch) a secret. The **period key**
  is derived from it through the MLS exporter. Every stored message,
  edit, reaction and stream batch of that period is encrypted under it
  with a random nonce (XChaCha20-Poly1305, so two processes can never
  repeat a nonce) and **signed by the sending device's key**. The
  signature matters: every member holds the same period key, so only a
  signature shows who wrote a message.
- Reading a message changes no key state. It can be decrypted again
  later, by another device of the account, or by the iOS extension
  without writing anything.
- Every device saves each period key it learns into its account's
  vault.
- **Given up:** someone who obtains a device's keys and vault can read
  whatever the server still holds for that account's groups. They could
  read that device's own cache anyway; the extra exposure is bounded by
  the server's window.
- **Kept:** a removed member or revoked device gets no later period
  key; the server and vendor read nothing; membership is still agreed
  and authenticated by MLS.
- **This is a thin layer of our own on top of the standard.** It should
  stay this small and be reviewed by an outside cryptographer before
  public release. M10-M13 still compare it with standard per-message
  keys; if they show no real gain, the standard wins.

**Changing the key on a schedule (N36, agreed by Aryan 2026-11-16).**
The first device to send in a group on a new day commits a key change
first; idle groups do not change. Devices and the vault delete period
keys older than the server's window. That gives forward secrecy with a
delay equal to the window (7 days), and makes a newcomer's span true by
keys, not only by the server's word. Costs: one commit per active group
per day; a device that was asleep must apply that commit before it can
show the day's first notification in the group (M37; M12 on iOS); two
vault rows per account per active group per day.

## 6. The server contract

Written so either shortlisted backend can implement it (BACKENDS.md).
The reference model (N25) is the executable form of this section, and
M18 checks a real server against it.

### 6.1 What the server may see (N7)

Ids, sizes, timestamps, states, counters, public keys, opaque tags.
Never: names of groups, topics, machines, workspaces, tools or files;
message text; who a message is addressed to, except the optional
"notify these accounts" mark (8.8).

### 6.2 Durable tables

| Table | Holds | Trimmed? |
|---|---|---|
| server | Server id and key, owner account, API version range, limits, usage counters | no |
| accounts | Account id, kind, owner (for agents), username, avatar id, status | no |
| device_list | The signed entries (4.2) | no |
| devices | Device id, account, public keys, kind, scope, push handle, last seen, last operation number and its result, revoked time | no |
| key_packages | One-time join packages per device | used once |
| groups | Group id, kind, epoch, last sequence number, truncated-up-to mark, public group info | no |
| members | Group, account, role, and the sequence number that account may read from; and group, device (the delivery list) | no |
| group_state | Newest encrypted snapshot and version per group | no |
| events | The recent window: group, sequence number, time, sender device, kind, epoch, push marks, ciphertext | **yes** (6.6) |
| direct | Device-to-device envelopes awaiting pickup | after pickup or 7 days |
| vault | Encrypted items per account | no |
| invites | Invite id, inviter, target groups, passphrase verifier, attempts, expiry, use | on expiry |
| files | File id, group, size, devices still to fetch, expiry; the chunks | **yes** (8.6) |
| agents, runners | Cap, limits; slots, capability tags, lease bookkeeping | no |
| work_items | COORDINATOR.md's table, plus kinds `dibs` and unassigned tasks (8.11) | done items after 7 days |
| memory | Encrypted agent memory entries; own quota (M) | no |
| mutes | Per account: muted groups and topic tags | no |

### 6.3 The event envelope

Outside the ciphertext, visible to the server: group id, sequence
number, server time, sender device, kind (message, commit, proposal,
ephemeral), epoch, the sender's operation number, optional push marks
(topic tag; accounts to notify even if muted), optional work reference
(item id and fence), size.

Inside the ciphertext: event id (random, chosen by the sender, the
stable name other events refer to), type and version, a plain-text
fallback for clients that do not know the type (C14), topic id, content,
references (reply to, edit of, delete of), and for agents the root human
event and hop count (N20, N23).

### 6.4 Operations

All over one WebSocket per device, plus HTTPS for files and for the
notification extension. Each names an API version.

- Session: `hello` (signed challenge, sync token) then a stream of
  missed events, then live events; `ack` (highest sequence number held,
  per group, sent in batches); `bye`.
- Events: `send`, `commit` (with membership statement, new group info
  and state snapshot), `stream` (ephemeral), `fetch` (events after N,
  for gaps).
- Accounts and devices: `append_device_entry`, `get_device_list`,
  `put_key_packages`, `direct_send`, `vault_get`, `vault_put`.
- Groups: `create_group`, `get_group_info`, `get_state`.
- Invites: `create_invite`, `redeem_invite`, `revoke_invite`.
- Files: `file_put`, `file_get`, `file_done`.
- Push: `set_push_handle`, `set_mutes`.
- Work queue: COORDINATOR.md's operations, with `complete` carrying the
  final message (C11.5), and `dibs`, `board_add`, `board_claim` (8.11).
- Owner: `set_limits`, `usage`, `reset_account`, `export`, `import`.

### 6.5 Ordering, catch-up and idempotency (N8, N9)

- Each group has its own sequence, with no gaps. A device knows it
  missed something when it sees a jump, or when `hello` reports a later
  number than it holds.
- `hello` carries an opaque **sync token** from the last session. The
  server answers with everything the device missed across all its
  groups in one stream. The token's meaning is the server's business, so
  the server can be one unit today and several later without changing
  clients.
- **Each device numbers its own operations** and sends them in order.
  The server stores the last number and its result per device. A repeat
  of the last operation returns the stored result; an older number is
  refused. That is LESSONS.md 9 at the cost of one row per device
  instead of a key per event. If one operation in flight per device
  proves too slow for a busy runner (M1), the server keeps a short
  window of recent results instead of one.
- A device applies an event only if its sequence number is the next one
  for that group; anything else triggers `fetch`.

### 6.6 The recent window and truncation (N10)

- The server keeps each group's recent events. It does not delete on
  delivery: the window is what a new device, a web session or a
  newcomer reads. Three owner settings bound it (agreed by Aryan
  2026-11-16):
  - **Days:** default 7 (Aryan's choice). This is what users are told.
  - **Events per topic:** a cap, default about 1,500 (to be set from
    M2 and M8). Per topic, not per group (Aryan's choice): this app is
    used for work, with few groups reused through many topics, so one
    busy topic, such as agents talking to agents, should not cost its
    neighbours their week. The server counts by the opaque topic tag
    (8.5), so it needs no names. Group changes (commits, state) belong
    to no topic and are not capped. A cap per person does not work: a
    message in a group of ten is stored once, not ten times.
  - **Storage budget for the whole server:** default half of what the
    plan allows.

  Trimming order: events older than the days; then a topic's overflow
  beyond its cap; then oldest first across all groups until the server
  is under budget.
- **A trimmed event leaves a marker.** Trimming one topic leaves holes
  in the group's sequence. So the server replaces a trimmed event's
  content with a small marker (sequence number, topic tag, "trimmed").
  The sequence stays unbroken, a device catching up is told exactly
  what was trimmed, and markers are removed once past the days limit.
- **Held for people who are away (N38, adopted 2026-11-16).** As
  WhatsApp does for undelivered messages: events that no device of some
  member person has received yet are kept past the window, up to 30
  days, so a person whose only device was off for two weeks loses
  nothing. Agents do not hold events back. This needs one coarse record
  per account of how far it has received, written on disconnect and at
  most hourly; being stale only makes the server keep a little more.
  Cost: groups with an absent person keep up to 30 days instead of 7.
- Apart from that record the server keeps no read position; each
  device holds its own sync token. Acknowledgements otherwise exist
  only to decide when to push (8.8).
- An account may fetch a group's events only from its read-from point,
  set when it was added (8.3).
- At the storage limit: files first (oldest first), then events (oldest
  first across groups). Never device lists, membership, group info,
  state snapshots, vaults, live work items or memory.
- Every truncation moves the group's **truncated-up-to** mark. A device
  that needed older events shows a gap and fills it from one of the
  person's other devices or from its backup (8.3). Truncation is never silent (M20).

### 6.7 Limits and the budget governor (N28)

- Rate limits per device, per account and per agent, with per-minute
  and per-day windows (P5), in memory with coarse persistence.
- The server meters its own use of every vendor quota (requests, rows,
  run time, storage) and knows the plan's limits (typed by the owner if
  it cannot read them, decision 10).
- As any quota passes thresholds the server sheds load in a fixed
  order, and tells clients so they can show it:

| Share of a daily quota | Action |
|---|---|
| 70% | Stream batches slow to one a second |
| 85% | Streaming off (final answers only); agent-to-agent triggers deferred |
| 95% | People's messages and their agents' direct replies only; banner to all; owner notified |

People's messages are never shed before everything else is (T13, M9).

### 6.8 Authorization

Every operation is checked against the caller's device, account, group
membership, role and (for the queue) agent and fence. The full matrix
(operation by kind of caller: member, former member, revoked device,
another agent's runner, group admin, server owner, stranger) is data in
the test suite, and the same table drives the reference model and the
real server (M27). This generalises LESSONS.md 15.

## 7. The client engine

**Store.** One SQLite database per identity, encrypted whole (SQLCipher
style, not record by record) with a key the device keeps in the
system's secure store; wiped on logout. Tables: servers and
accounts, groups and state, events (plaintext, with full-text search),
encryption state, outbox, files, cursors, orphans (edits and deletes
whose target has not arrived), backup index.

**State is a fold over the log.** The engine applies events in sequence
order. Any subset replayed in order (live sync, reading the server's window, backup
restore) must give the same result for the events present. Edits,
deletes and reactions whose target is missing wait in the orphan table
and apply when it arrives (M19).

**Outbox.** A user action is written to the store and the outbox in one
transaction and shown at once as pending. The outbox sends in order,
encrypting at send time, with backoff and jitter. A lost reply is
retried with the same operation number. "Retry, epoch changed" means
catch up and encrypt again.

**Connection.** One WebSocket per server. Keep-alive is protocol pings
answered by the vendor's edge without waking the server. An idle client
sends nothing else (LESSONS.md 10, M21). On reconnect: `hello` with the
sync token. A harness opens one connection for its machine and
authenticates each of its runners on it (N35), so a computer running
five agents costs one connection.

**Several logins (N30, A4).** The app holds a list of logins, each a
(server, account) pair with its own database, keys, connection and push
registration, and a simple switch between them. Two logins may be on
different servers or on the same server under different usernames: the
case is two people sharing one device. It is a convenience, not a wall
between those two people; a per-login app lock can come later.

**Diagnostics (N34).** The engine keeps a content-free ring log
(operation, ids, timings, error codes) that a user can export. Every
"why did this not arrive" must be answerable from it and from the work
item's timeline, because nobody can read the server's data to find out.

## 8. Flows

Each flow lists steps, what happens when it fails, and its tests.

### 8.1 Setting up a server (decisions 9, 10, 27)

1. The owner chooses "Create a server". The app explains what the owner
   will be able to see and do (section 2) and what the free plan carries
   (section 1).
2. The owner signs in to the vendor in the browser and approves the
   permissions the app lists. Both candidates offer this (Cloudflare
   since June 2026); no token is pasted, and it works from a phone.
3. The app, through the vendor's API: checks the token; uploads the
   server code it carries; sets a one-time setup secret.
4. The app calls `init` with the setup secret and the owner's first
   device key. The server creates its key pair, the owner's account and
   device list, and refuses any later `init`.
5. The app pins the server id (derived from the server key), creates
   the owner's recovery key, and offers to link backup.
6. The owner sets limits or accepts defaults. The app keeps the sign-in
   grant in the system's secure store for upgrades (A14); the owner can
   revoke it from the vendor's account page at any time.

Fails: any vendor step can be re-run; the upload is idempotent; `init`
is single-use, so a half-finished setup is finished by repeating step 4
with the same secret. Tests: M7 (scripted, nightly, against a real
account), M35 (three non-engineers, unaided, under ten minutes).

### 8.2 Invite and join (decisions 27, 39; N32)

1. The inviter chooses the server only, or also groups. The app creates
   an invite id, a random invite secret, and a passphrase (generated by
   default).
2. The app registers with the server: invite id, a slow hash of the
   passphrase, expiry, single use, attempt limit, target groups. It
   posts in each target group the id of a pre-shared key that members
   derive from the invite secret and passphrase.
3. The inviter sends the **blob** (link or QR) by one channel and the
   passphrase by another. Blob: server address and id, invite id,
   invite secret, the inviter's fingerprint, format version. No
   credential of any kind.
4. The joiner's app pins the server id and the inviter's fingerprint,
   asks for the passphrase, and redeems the invite. The server checks
   the hash (attempts limited) and creates the account with the
   joiner's first device as the first device-list entry.
5. The joiner's device joins each target group with an external commit
   that includes the pre-shared key. (Measured 2026-11-16, M14: this
   works in mls-rs; a member who does not hold the key cannot apply the
   commit, so the inviter's device must post the key in the group
   before the blob can be used; and the library accepts an external
   commit with no key at all, so every client must itself refuse one
   from an account that is not already in the group.) Members accept it because only a
   holder of both secrets could have built it. No member needs to be
   online and no admit step exists (decision 39).
6. The group shows "X joined with Y's invite". The inviter's devices get
   a one-tap "remove". The newcomer sees earlier messages as the invite
   allows (default 7 days): the inviter's device shares those period
   keys when next online (8.3).

Fails: wrong passphrase counts an attempt; expired or used invites are
refused; a server that admits someone without the secrets cannot get
them into a group (members refuse the commit). If M14 shows the
libraries cannot do an external join with a pre-shared key, the
fallback is: the account is created at once, and group membership is
added by the first member device that comes online and holds the
invite record. Tests: M14, M27, M28.

### 8.3 New devices, newcomers and history (decisions 5, 6; N14)

**Linking a device.**

1. The new device shows a code holding its public keys. An existing
   device scans it and shows the new device's name to confirm.
2. The existing device signs an "add" entry on the device list and sends
   the account key wrapped to the new device.
3. The new device signs in and reads the vault: folders, settings, read
   marks, group list and **period keys**. It receives the group state
   snapshots.
4. It reads the server's window for its groups by itself, newest first.
   The chat list is usable after step 3; recent messages appear as they
   download.
5. It self-joins its groups by external commit, most recent first, so
   that it can send and can learn new period keys directly. A group is
   readable before its join completes and writable after.
6. Older than the window: from the Drive backup if one is linked (8.7).
   Otherwise that history is not on this device.

With the recovery key instead of a sibling: the new device signs its own
"add" entry with the recovery key and unwraps the account key from the
recovery copy. Steps 3-6 are the same, and no other device needs to be
online.

**A newcomer to a group (A3: yes).** The adder picks one of three; a
group setting can limit the choice.

1. *Nothing earlier.*
2. *The server's window* (the default): the membership statement gives
   the server the newcomer's read-from point, and the adder's device
   posts the period keys for that span. Immediate, and enforced by keys
   to the day (N36).
3. *Up to 30 days, copied in the background:* the adder's device packs
   the older messages and sends them to the newcomer's devices, the
   same way a person's own devices copy history (N39). Slower, and it
   depends on the adder's device staying online.

**Catching up is newest first.** A device that connects for the first
time, or after any absence, fetches the most recent events first, in
pages, so the chat list and the latest messages are usable at once.
Older events in the window, and any copy from another device, fill in
behind (M11, M22).

**A device that was away longer than the window.** Three cases.

1. *The whole person was away* (no device of theirs online, including
   the case of a person with one device): the server held their events
   for up to 30 days (N38), so the device catches up from the server as
   usual. After 30 days those events are gone from the server, and only
   another member could supply them; that is not in v1.
2. *Another of their devices was online:* that device has the events.
   The returning device asks the account's devices; one that holds the
   missing events packs them, encrypts them to the asking device and
   sends them through the file path (8.6). If none is online, the
   returning device reads the backup that the other device wrote.
3. A device's own backup never helps here: it cannot contain what the
   device did not receive.

**Copying history between a person's devices (N39, adopted 2026-11-16).** The
same packing serves a bigger use: when linking a new device, "copy
everything from this device" instead of only the server's window. It
reuses the backup's segment format and the restore path (8.7), so the
new work is the request and offer between the two devices, resuming
after interruption, and limits so a large copy does not swamp a free
server. It gives full history to people who do not want Drive. A direct
transfer over the local network, without the server, is a later
refinement.

Fails: a join that loses a race retries; a missing period key is asked
for again from any sibling device or member; nothing blocks sending and
receiving new messages. Tests: M11 (200 groups), M15, M19.

### 8.4 Send and receive

1. The app hands the engine a message; store and outbox are written in
   one transaction; the message shows as pending.
2. The engine encrypts for the current epoch and sends `send`.
3. The server checks the session, membership, rate limit, epoch and
   operation number; assigns the next sequence number; stores the event;
   writes it to every connected member socket; starts the push timer for
   the rest (8.8); replies with the sequence number and time.
4. The sender marks it sent. Receivers verify the sender's signature
   against the device list, decrypt, store, show it, and acknowledge in
   batches.
5. The event stays on the server until it leaves the recent window
   (6.6).

Fails: see section 9. Tests: M1, M16, M17, M21.

Edits, deletes and reactions are events that refer to the target's event
id; they are applied by the fold and wait as orphans if the target is
absent. Typing and presence are ephemeral events: not stored, not
pushed.

### 8.5 Topics, read marks, folders (decisions 14, 15; P6 as amended)

- A topic is an id inside the ciphertext. Creating or renaming one is a
  group state change (5.5).
- Outside the ciphertext each message carries an **opaque topic tag**,
  a short keyed hash of the topic id under a salt in the group state.
  The server can match tags against a device's mutes but learns no
  names (C8.4).
- Unread counts are computed on the device from its store. Read marks
  ("read up to sequence number S in topic T") are written to the vault
  so that the person's other devices agree (C10.4).
- Folders are vault data.

Tests: M25 (mute), M19 (marks survive restore).

### 8.6 Files (decision 8; N17)

1. The sender encrypts the file on the device with a random key, in
   4 MiB chunks, and uploads the chunks under a random file id.
2. The message carries file id, key, hash, size, name, type and a small
   inline preview.
3. Devices fetch when the user opens it (small images automatically).
   Runners fetch when a task needs it. Each reports `file_done`.
4. The server deletes the file when every device on the group's list at
   posting time has reported, or at the time limit (owner's setting,
   default 7 days), or earlier under storage pressure (6.6).
5. After deletion a device shows "expired on the server"; any device
   that still has it can re-upload on request.

Fails: uploads resume by chunk; a hash mismatch discards the download.
Tests: M8, M16 (files included in the soak).

### 8.7 Backup and restore (decisions 6, 7; N15)

- **Role:** the long-term store. The server keeps only the recent
  window; a native device's own database and this backup hold the rest.
  Always encrypted; there is no unencrypted option (A10).
- **What:** plaintext events as sealed **segments** per group and
  sequence range, compressed and encrypted under the backup key; plus a
  manifest (format version, the servers this person is on, the backup
  key wrapped to the recovery key). Files up to a size cap (A10).
  Never encryption state.
- **Where:** the user's Google Drive app-data folder, behind a small
  storage interface so another place can be added (C17).
- **Who writes:** any native device with Drive linked. A segment is
  sealed after 500 events or a day; before uploading, a device lists
  what exists and skips ranges already covered. Two devices uploading
  the same range is harmless.
- **Restore:** list, download newest first, apply through the fold with
  insert-or-ignore on event id. Overlaps merge by themselves.
- **Deletes:** a "delete for everyone" is replayed on restore; a monthly
  compaction rewrites segments without deleted content. Until then the
  old segment still holds it, and the app must not claim otherwise.
- **Agents:** a runner backs up only where its owner has linked Drive
  on that machine. Elsewhere the owner is told at enrollment that this
  runner has no backup and starts without history (decision 7).

Tests: M19 (two devices, overlap, edits, deletes, orphans: restored
state equals a live device's), M31.

### 8.8 Push (decision 38; N18)

**Registering.** The device gives its Apple or Google token to the relay
together with the server's public key. The relay returns a **sealed
handle**: the token encrypted under the relay's own key and bound to
that server. The device gives the handle to its server. The relay keeps
no table; the server never sees the token.

**Deciding to push.** For each member device, when an event is stored:

1. Runners and desktop apps: never pushed.
2. Skip if the account muted the group, or muted this topic tag and is
   not in the event's "notify anyway" marks.
3. If the device has a live socket, send there and wait about 3 s for
   its acknowledgement; if none, push. If it has no socket, push now.
   The app sends `bye` when it goes to the background so the common
   case is immediate. The 3 s timer lives in memory; a coarse durable
   timer re-checks unacknowledged events, so a server restart cannot
   swallow a push.

**Sending.** The server signs a request to the relay: handle, a collapse
id, and the ciphertext itself if it fits (about 3 KB), else just group
id and sequence number. The relay checks the signature against the
handle, rate-limits per handle, forwards to Apple or Google, and tells
the server when a token is dead.

**Android.** A high-priority data message wakes the app; the engine
decrypts (fetching first if needed) and posts a local notification.

**iOS.** A visible push ("New message") with `mutable-content`. The
notification extension opens the shared store under the lock. If it
already holds the message's period key it decrypts without writing any
key state. If not, it takes the key from the vault if a sibling saved
it, or applies the group's pending commits (each one transaction), then
decrypts and rewrites the notification. If it cannot finish in about 20 s the placeholder shows
and the app completes the work when opened. Apply for the filtering
entitlement; do not depend on it.

**Web.** One web app means one push key, so servers cannot each send
Web Push with their own keys as decision 38 assumed. Web Push goes
through the relay like the phones. The service worker decrypts with a
period key it already holds, or shows the placeholder.

Fails: relay down means no phone notifications anywhere until it is
back (messages still arrive when the app opens); a dead token drops the
handle. Tests: M12, M23, M24, M25, M26.

### 8.9 Creating and enrolling an agent (decision 11; N19)

**Create.** The owner's app creates the agent account (first device-list
entry signed by the owner's device), its profile, its control group
(the owner's devices), and its server-side numbers: cap, rate limits.

**Enroll a runner ("log the agent in" on a computer).**

1. The owner's app asks the server for an enrollment: agent, scope (all
   groups, or named ones), 10-minute expiry. The app shows a one-time
   code.
2. On the target computer the harness takes the server's address card
   and the code, creates runner keys in the system's secure store, and
   presents them with the code and the machine's name.
3. The owner's devices show: "Enroll <machine>, fingerprint <words>,
   scope <...>?" The harness shows the same words. If the machine is not
   one of the owner's, the app adds the warning from C15.
4. On approval the owner's device signs the "add" entry, and wraps the
   agent's account key (or only the scoped memory keys) to the runner.
5. The runner reads the agent's vault, self-joins the agent's groups in
   scope and the control group, reads the server's window with the
   agent's period keys (8.3; older history from backup if this machine
   has one), and registers its capability tags and slots.

Fails: a code is single-use and expires; without approval nothing is
signed and the runner holds no keys. Tests: T7 (key theft, per system),
M27, M30.

### 8.10 Triggers, attending and tasks (P1, P2; N21)

As COORDINATOR.md sections 1-5, with these changes from C11.

1. A runner that sees a trigger for its agent creates the **attend
   item** on the server first (decision 16). Only the agent's own
   runners may create items for it.
2. **The acknowledgement is the work item itself.** Members' apps get
   small notices of work-item changes for their groups and render them
   on the triggering message: seen, queued (position), working (since),
   waiting for approval, failed. No acknowledgement message is posted,
   stored or pushed, and statuses are not triggers.
3. **Fast path:** agent idle, addressed by a person who is allowed to
   instruct it: the harness creates the attend item and one task in a
   single request and starts work with no model call. **Otherwise** an
   attend turn runs on the cheap model (decision 24) over all pending
   attend items and decides: ignore, reply, tasks for itself, delegate
   by mention, or put on the board (8.11).
4. Attend turns use the same claim as tasks, with a fixed cap of one
   per agent. There is no second lock.
5. `claim_task` checks the agent's cap, the runner's slots and the
   capability tags, atomically (P2). One agent process per claim.
6. Every write a task makes (messages, stream batches, `complete`)
   carries the item and fence; stale fences are refused.
7. **`complete` carries the final message.** The server stores the
   message and closes the item in one transaction (T12).
8. **Effects journal.** Before a tool call that the tool's description
   does not mark as repeatable, the harness records "effects started"
   on the item. If the task later loses its lease, it is not re-queued:
   it moves to "needs owner" with the question "the earlier attempt may
   have done X; retry?" Items with no such record retry automatically up
   to the attempt limit (T10).
9. **Workspaces:** a git worktree per task where the workspace is a git
   repository; otherwise one task at a time per workspace (D15).
10. **Context:** each task starts from the topic's history in the
    runner's store plus the agent's memory, so it can run on any
    runner. A runner that still has a warm session for the topic is
    preferred in placement.
11. A per-task time limit (owner's setting) parks the task and asks the
    owner whether to continue.

**Authority (N20).** Before any tool runs, the harness works out the
task's power:

- Find the root human message by following the chain inside its own
  store, checking each hop's sender against the device lists.
- Class of the root human for this agent: owner, allowed by the owner,
  other member, unverifiable.
- **Two modes per runner, set by the owner (A6).** *Dangerous tools
  off:* the agent loop and chat tools only (read the chat, reply, use
  files that are in the chat, memory). *Dangerous tools on:* local
  capabilities as the owner configured them (agent programs, shell,
  files, network).
- The owner's own requests run in the runner's mode. **Anyone else's
  requests run with dangerous tools off unless the owner has allowed
  it:** by a standing allowance for that person or group, or by
  answering a permission poll for that one request (8.13).
- Power never grows along a chain: a task gets the least of what the
  root human and every hop were allowed.

**Loops (N23).** Each agent message carries the hop count since the root
human message. Beyond the owner's hop limit the harness does not
auto-respond unless addressed by a person. Rate limits (P5) remain the
server-side backstop. T14 decides whether the hop limit earns its
place.

Tests: T1-T8, T9 (authority), T10, T12, T14.

### 8.11 Routing and the task board (decisions 34, 37; N22)

For a message that names no agent, each agent's harness applies, in
order:

1. Owner's setting "addressed only" for this group: ignore.
2. This agent is the group's lead: attend.
3. A lead exists and has a runner online: ignore and wait to be asked.
4. No lead, or the lead has been offline for the grace period: run the
   cheap filter. If it accepts, call `dibs` on (group, event). The
   server's unique key gives one winner; the winner attends, the rest
   stand down.

The lead assigns work **by mentioning the agent in the topic**. That is
an ordinary trigger for the named agent, visible to everyone, and
carries the root human's power, not the lead's.

The **board** holds work nobody can take now. A board item is a task
with no agent: created by an attend turn or by a person, unique on
(group, source event, task key), pointing at the message that describes
it. `board_claim` is `claim_task` plus "set the agent", and is refused
to non-lead agents until a short lead window has passed if the lead is
online. One table, one claim rule, one lease scheme.

Tests: T11 (three agents, lead online and offline: each item taken
exactly once, window honoured).

### 8.12 Streaming (decision 33, L; N5)

The runner sends `stream` batches every 250-500 ms (the server may
widen this, 6.7): ephemeral, encrypted under the group's period key like any message,
tagged with stream id, offset, item and fence. The server relays to
connected member sockets and stores nothing. A device that joins late
shows the tail and waits for the final message, which replaces the
stream. Agents never act on another agent's stream, only on final
messages. Tests: M6, T12.

### 8.13 Permissions (decision 36, P3)

1. An ACP agent asks the harness for permission. The harness checks the
   task's power (8.10). If the policy allows, it answers at once.
2. Otherwise it posts a request in the agent's control group (nominees
   and their separate group are v2, A9) naming the originating topic and message, the
   tool and a summary, and moves the item to "awaiting approval". The
   agent process stays alive, parked: it keeps its lease but frees its
   slot.
3. The owner's apps show a poll inline in the
   originating topic, to them only.
4. The first answer from an allowed device wins. The harness verifies
   the answering device against the device lists and its policy.
5. On "allow" the harness re-acquires a slot, then releases the agent's
   pending request. On "deny" or timeout the agent is told no.

Fails: runner dies while parked: the lease expires and the task restarts
or goes to "needs owner" per the effects journal. Tests: T8.

### 8.14 The control channel (decision 26, P4)

- Numbers the server enforces (cap, rate limits, runner slots) are set
  on the server by the owner's device through the API.
- Everything else is a typed, versioned event in the agent's control
  group: model, effort, tool policy per requester class, auto-approve
  rules, workspace map, schedules, capability tag names, hop limit,
  time limit. **The harness obeys a setting only if the sending device
  is on the owner's device list;** a runner cannot change settings.
- The harness may ask apps for things from a fixed list (open a file
  that is in the chat, show tasks and machines, show a text status).
  Apps ignore anything not on the list.
- It is the only path between app and harness, on the same machine or
  not (C12).

Tests: T8, M27, M29 (malformed and unknown control events).

### 8.15 Agent memory (decision 35, M; N33)

Entries are (agent, entry id, version, scope tag, ciphertext), encrypted
under the memory key for that scope (global, or one group). Writes are
append or compare-and-set on version, never whole-file overwrite.
Memory keys live in the agent's vault; a scoped runner is given only its
scopes' keys. Memory has its own quota and is outside truncation. When a
runner is revoked, new entries use a new key version.

Test: T15 (two parallel tasks lose no entry; a scoped runner cannot
decrypt other scopes).

### 8.16 Revocation, removal, reset, deletion

**Revoking a device or runner.**

1. Any device of the account (for a runner: of the owner) signs a
   "revoke" entry.
2. The server acts at once: closes the socket, refuses the device's
   signature, removes it from every delivery list, expires its leases
   (its tasks re-queue, 8.10), drops its push handle.
3. The server lists the group removals still owed. The first eligible
   member device online commits each removal (same account first, then
   an admin, then any member). Until then the revoked device receives
   nothing new, because of step 2.
4. The account key rotates; for agents, memory keys take a new version;
   the backup key rotates for new segments.

**Removing a member** is a commit by an allowed member that removes all
of that account's devices, with the membership statement the server
applies (N12).

**Reset by the server owner** (A12): a new first entry for the same
username, marked "reset". Every contact's client shows a security
warning. Old history is not recoverable by the reset account.

**Deleting an account** removes its devices from all groups, its vault,
and its server records.

Tests: M30 (server cut under 1 s; time to the cryptographic cut; a
revoked runner cannot read, post or claim), M31.

### 8.17 Upgrades, compatibility, export and move (decision 40; N26, N27)

**Three things must stay compatible.**

| Between | Rule |
|---|---|
| App and server | The server states the API range it speaks. An app supports servers up to 12 months old. Too old: the app says so and goes read-only. |
| App and app | Inside the ciphertext every event has type, version and fallback text. Unknown types show "update to see this". A group uses a new capability only when every member's device advertises it (MLS records this per leaf). |
| App and its own data | Local store, backup segments, invite blobs and control events carry format versions; readers accept older versions. |

**The upgrade button.**

1. The control panel shows the new version and whether any member's app
   is too old for it.
2. The owner's app exports the server's durable state to the owner's
   device, encrypted.
3. It uploads the new server code (carried in the app). The server
   applies schema changes on first run. Schema changes only add.
4. The app runs a short conformance check against the live server.
5. On failure the app re-deploys the previous code; if data was
   damaged, it restores from the export.

**Server identity and moving (N27).** A server is its key, not its
address. The owner's device signs an **address card** (server id,
address, API range). Moving means: export, import on the new host
(including the server key), sign a new card. The old server serves the
new card while it lives; clients follow a card only if the owner's
signature verifies.

Tests: M32 (three app versions against three server versions), M33
(failed upgrade rolls back; export then import gives the same state
hash).

### 8.18 The web app (N29; in scope since 2026-11-16, design proposed)

One web app, hosted by Aryan, used with any server. It is a full client
for devices that have no native app. It is not presented as a
replacement for the native apps, and it states its risks where it is
used: the page's code is trusted on every load, and the browser may
erase its storage.

1. **Unlock.** The user gives the server's address card and unlocks the
   account key with a passkey (PRF extension) or the recovery key. The
   passkey's copy of the account key sits on the server wrapped under
   the passkey's secret. That secret is random, so the server owner
   cannot guess it, unlike a password (C3).
2. **Become a device.** The session creates device keys in the browser
   and adds itself to the device list, signed with a web enrollment key
   kept in the vault. The account's other devices are told.
3. **Read.** With the period keys from the vault it reads the server's
   window by itself. No other device needs to be online.
4. **Write.** It self-joins a group when the user opens it, then sends
   and receives like any device, and saves new period keys to the
   vault.
5. **Go away.** A web device is removed after some idle days (default
   7, matching the window), on sign-out, or by any other device of the
   account. If the browser erased its storage, the next visit is a new
   device.
6. **Push.** Web Push through the relay (8.8).
7. **Storage.** The engine runs as WebAssembly with SQLite in the
   browser's private file storage; one tab writes and the others go
   through it.

A web user does not get: history older than the server's 7-day window,
backup, or agents that use local tools.

Hosting rules: static files only, a strict content security policy, no
third-party scripts, deploys signed and logged. A browser extension
that checks the page against published hashes comes later.

Open points: passkey PRF support differs by browser and passkey manager
(fallback: the recovery key). The web enrollment key makes "can read the
vault" equal to "can add a device"; that is the recovery key's power
too, and the app should present a passkey as exactly that.

Tests: M36 (unlock, read the window alone, send, idle removal, erased
storage), M24 and M25 for web push, M28 (a web device added without the
enrollment signature is refused).

## 9. Failure behaviour

| Failure | What happens |
|---|---|
| Reply to a send is lost | The outbox repeats the same operation number; the server returns the stored result; one event |
| Socket drops | Outbox waits with backoff; on reconnect `hello` with the sync token replays what was missed |
| Client is killed mid-receive | Decrypt-and-store was one transaction; on restart the event is fetched again or already stored |
| Group changed while sending | "Retry"; the sender catches up and encrypts again |
| Two commits race | The server accepts one; the other device retries on the new epoch |
| Device's encryption state is damaged | Self-join replaces its leaf; it reads what it missed from the server's window |
| Device offline past the window | If the whole person was away, the server held their events for up to 30 days and the device just catches up (N38). Otherwise it self-joins, reads the window, and fills the older gap from a sibling device or the backup that sibling wrote |
| Browser erased the web app's storage | The next visit unlocks again as a new device; the old one is removed when idle |
| Storage limit reached | Server trims files then events, oldest first, and marks gaps; never errors |
| Daily vendor quota nearly used | Governor sheds streaming, then agent-to-agent traffic; people's messages last |
| Server unreachable | Apps queue in the outbox and keep working from the cache; harnesses do not act (decision 16) |
| Server paused or deleted by the vendor | Apps keep all history; the owner restores or moves (8.17) |
| Relay down | No phone notifications; delivery on app open is unaffected |
| iOS extension times out or crashes | Placeholder shows; the app finishes on open; no message or key is lost |
| Runner crashes mid-task | Lease expires; re-queued, or "needs owner" if effects were journaled |
| Runner returns after losing its lease | Its writes carry a stale fence and are refused |
| Runner or device stolen | Revoke: cut at the server at once, cut cryptographically by the next member online |
| Upgrade fails | Previous server code is re-deployed; state restored from the export |
| Owner loses the vendor token | Owner signs in to the vendor again; nothing else depends on the token |
| User loses every device | Recovery key: full return. No recovery key: owner reset, history gone |
| Server shows a forged device list | Clients refuse it and alarm (4.2) |
| Agents loop | Hop limit stops auto-replies; rate limits bound the rest; both say so in the topic |
| Unknown event type from a newer app | Fallback text and "update to see this" |

## 10. Decision register

Status of all: **lean, not committed.** "Settled by" is the test that
commits or kills it. "A" marks a question for Aryan.

| N | Decision | Lean | Main alternative | Settled by |
|---|---|---|---|---|
| N1 | Envelope and targets | Section 1, with Aryan's sizes (A5) | Larger sizes, per-group server units | M2 |
| N2 | Identity | Signed device list, no passwords (accepted, A2) | Username and password | M28 |
| N3 | Recovery | Random recovery key, one for all servers; a passkey does the same on the web | Passphrase; none | M31, M36 |
| N4 | Group encryption | MLS, device per leaf, audited Rust library; mls-rs measured first | Sender keys (vodozemac) | M10 on macOS passed 2026-11-16 (below); M10 on Windows, Android, WebAssembly and M11-M13 still to run |
| N5 | Message and stream encryption | One period key per membership period; messages signed by the sender (decided, 5.6) | Standard per-message keys | M10-M13 |
| N6 | Backend shape | One SQLite-backed unit per server (Cloudflare) | Postgres (Supabase) | M1-M9 |
| N7 | What the server sees | Ids, sizes, states, opaque tags | - | No test: a rule; reviewed in M27 |
| N8 | Ordering and catch-up | Per-group sequence, opaque sync token | Global cursor; per-device inbox | M16, M17 |
| N9 | Idempotency | Per-device operation numbers | Key per event | M16 |
| N10 | Server storage | A recent window bounded by days (7), a per-topic event cap and a server storage budget, all owner settings; trimmed events leave markers (agreed) | Days only; a cap per group or per person | M8, M20 |
| N11 | Epoch rule | Server accepts current epoch only; sender re-encrypts | Receivers keep old epoch keys | M16, M13 |
| N12 | Membership | One request: commit plus stated change; clients verify | Server parses commits | M27, M28 |
| N13 | Group state | Event plus encrypted snapshot, re-uploaded per commit | State only in the log | M19, M11 |
| N14 | History for new devices and newcomers | Newest-first catch-up from the server's window with period keys; for newcomers: nothing, the window, or up to 30 days copied in the background | Re-encrypted bundles for everything | M15 |
| N15 | Backup | Log segments in Drive, always encrypted, files up to a cap (A10) | Database snapshot | M19 |
| N16 | Cross-device private data | Vault under an account key | Per-device only | M19 |
| N17 | Files | Client-encrypted chunks; delete on all-fetched or time | - | M8, M16 |
| N18 | Push | Sealed handles; ack timeout; topic tags and notify marks | Raw tokens on servers; entitlement only | M23-M26 |
| N19 | Agent identity | Sub-identity of the owner; one-time enrollment code plus approval; scoped runners (accepted, A2) | Agent password | T7, M30 |
| N20 | Authority | Root human, power only shrinks; two harness modes; others' requests use tools only when the owner allowed (decided, A6) | Any member may instruct | T9 |
| N21 | Queue amendments | Status from work items, fast path, atomic complete, effects journal, cap-one attend | COORDINATOR.md as written | T1, T10, T12 |
| N22 | Routing and board | Delegation by mention; board is an unassigned task; dibs key | Separate board queue | T11 |
| N23 | Loops | Hop count with a soft limit, plus P5 (no objection, A8) | P5 only (decision 20) | T14 |
| N24 | Client engine | One Rust engine, no screen, used by app, extension, harness, tests | Crypto-only core (decision 41) | M34; M12 |
| N25 | Server code | TypeScript, shipped in the app; a Rust reference model defines the contract | Rust on the server | M18 |
| N26 | Compatibility | API ranges, typed events with fallback, capabilities per group, additive schema | - | M32 |
| N27 | Server identity | Key plus owner-signed address card; export and import | Server is its URL | M33 |
| N28 | Quotas | Self-metering governor with a fixed shedding order | Storage only (decision 10) | M9, T13 |
| N29 | Web | In scope: one web app hosted by Aryan; a short-lived device unlocked by passkey or recovery key (decided; design in 8.18 proposed) | No web | M34, M36 |
| N30 | Several logins | A list of (server, account) logins, each with its own store, keys and push; derived recovery keys (agreed, A4) | One global identity | No test: a data-model rule |
| N31 | Build order | Section 11; Windows, macOS and Android first, iPhone last (A15) | - | Stage exits |
| N32 | Invite admission | Link or QR with a secret, plus a passphrase; external join with pre-shared key (agreed, A7) | Server-checked questions only (decision 39) | **M14 passed 2026-11-16 in mls-rs 0.57.1** (below), with two rules it showed are needed (8.2) |
| N33 | Agent memory keys | Versioned keys per scope in the agent's vault | One key for all runners | T7 |
| N35 | Harness connection | One connection per machine carrying all its runners | One connection per runner | M2 |
| N36 | Changing the period key on a schedule | Daily, by the first sender; keys older than the window deleted (agreed) | Change only when membership changes | M37; M12 on iOS |
| N37 | Harness shape | Agent loop and chat tools in the engine; local capabilities desktop only; browser harness after v1 (decided) | One desktop-only harness | No test in v1: a boundary in the code, reviewed at stage 3 exit |
| N38 | Holding events for people who are away | Up to 30 days when no device of a member person has received them (adopted) | A flat window | M20 |
| N39 | Copying history between devices | Gap fill and "copy everything" between a person's devices, reusing backup segments; the same packing serves a newcomer's 30-day option (adopted) | Backup only | M15 |
| N40 | Numbers, names, networks | Every limit is a default in settings; no product name in protocol or data; nothing tuned to one network | Constants in code | No test for the first two: checked in review at every stage exit. Network: the profiles in TEST_HARNESS.md |
| N34 | Diagnostics | Content-free engine log and work-item timeline | - | No test: reviewed at each stage exit |

Decisions that need no test because they are cheap to change: lease and
heartbeat lengths beyond T3, default limits, the grace periods in 8.8
and 8.11, segment sizes, chunk size, default retention.

### Measurements so far

**2026-11-16, encryption, on Aryan's Mac (Apple silicon), mls-rs 0.57.1
with its RustCrypto provider, X25519/ChaCha20-Poly1305/Ed25519. Code
and raw output: `spikes/rewrite-p/mls/`.**

| Operation | 10 leaves | 50 leaves | 150 leaves |
|---|---|---|---|
| Key change by one member, settled group: size / build / apply | 0.9 KB / 0.6 ms / 0.2 ms | 1.3 KB / 0.9 ms / 0.3 ms | 1.3 KB / 1.1 ms / 0.3 ms |
| Same, straight after everyone was added at once (worst case) | 1.3 KB / 0.7 ms / 0.2 ms | 4.6 KB / 1.4 ms / 0.3 ms | 12.9 KB / 3.2 ms / 0.4 ms |
| Same, after 10 more self-joins | 1.0 KB | 1.3 KB | 1.3 KB |
| Self-join by a new device: commit size / build / apply | 0.6 KB / 0.8 ms / 0.2 ms | 0.8 KB / 2.0 ms / 0.3 ms | 1.1 KB / 3.2 ms / 0.4 ms |
| Public group info a joiner downloads | 2.8 KB | 11.3 KB | 35.6 KB |
| Remove one member: size / build / apply | 1.0 KB / 0.7 ms / 0.2 ms | 1.5 KB / 0.9 ms / 0.3 ms | 1.3 KB / 1.2 ms / 0.4 ms |
| Add everyone at once: time / welcome size | 0.8 ms / 3 KB | 2.3 ms / 15 KB | 6.7 ms / 45 KB |

What it says:

- **M10's marks pass on this machine with a wide margin** (mark: any
  operation under 150 ms on a phone at 150 leaves, commits under 16 KB;
  measured: under 7 ms, largest 12.9 KB). A phone may be several times
  slower and still be far inside. Windows, Android and WebAssembly are
  still to run.
- **Self-joins did not degrade the tree** at this scale: the key-change
  commit stayed 1.3 KB after ten self-joins. This was the third of my
  own weak points (CRITIQUE.md).
- **The daily key change is cheap:** about 1.3 KB and a millisecond. It
  is small enough to travel inside a push together with a short
  message, which helps the "first notification of the day" case.
- Deriving the period key from the group's secret takes a microsecond,
  and all members derive the same one. A standard MLS message adds 262
  bytes to the content; the period-key form needs about 110 (nonce,
  tag, signature).
- **M14, the invite join, works:** a newcomer with the right secret
  joins with no member online and derives the same period key; a
  newcomer with a wrong secret is refused by every member
  (`InvalidConfirmationTag`); a member that does not hold the key
  cannot apply the commit (`MissingRequiredPsk`). Two rules follow, now
  in 8.2. This was the first of my own weak points.
- mls-rs also publishes a browser crypto provider and a SQLite state
  store, which the web app and the engine's single-transaction rule
  need. Not yet tried.

## 11. Build order (N31)

A stage starts only when the previous stage's exit tests pass. Nothing
is added to a stage in progress.

| Stage | Builds | Exit tests |
|---|---|---|
| P. Prototypes (throwaway) | Two candidate servers and a load client; the encryption on macOS, Windows, Android and WebAssembly, plus a build-and-speed check on iOS so the engine stays able to run there; a key-theft attempt on each desktop system | M1-M9 (choose the backend); M10, M11, M13-M15 (confirm or replace the encryption design); T7 |
| 0. Referee | Repository, CI, engine skeleton on all targets, command-line client, reference model, fault-injecting test rig | M17, M18, M34 run on every commit |
| 1. Messaging | Device lists, vault, groups, period keys, send, sync, the recent window, device linking, newcomers; macOS, Windows, Android | M1, M11, M13, M15-M22, M27, M28, M37 |
| 2. Android | Relay, Android push, backup and restore, files, recovery, gap fill from a sibling | M8, M19, M23-M26 on Android, M31 |
| 3. Agents | Harness, sandbox, enrollment, attend and task queue, authority, permissions, control channel, streaming | T1-T10, T12-T14, M6, M30 |
| 4. Owners | Guided setup, limits and usage panel, governor, upgrade, export and move, invites | M7, M9, M14, M32, M33, M35 |
| 5. Web | The web app (8.18): engine in the browser, passkey unlock, web push through the relay | M36; M24, M25 on the web |
| 6. Teams of agents | Roles and lead routing, board, shared memory, folders | T11, T15 |
| 7. iPhone and Linux | The iOS app with its notification extension and Apple push through the relay; Linux desktop | M12; M23-M25 on iOS |

## 12. Not in v1

Federation; contacts or groups across two servers (much later, if at
all, A11). Calls (probably never, A11). The browser harness (N37).
Permission nominees (A9).
Disappearing messages; public and very large groups (planned later,
A11). Mid-turn migration and workspace sync
between machines (decision 4). Plugins and MCP (decision 31). Cost
budgets per chain (decision 23). The trained triage model (decision
24, hook only). Server-side wake-ups for agents. Several owners per
server. Moving one group between servers. Reproducible builds. A second
backup place. Post-quantum ciphersuites (MLS allows changing suite
later by re-creating groups).
