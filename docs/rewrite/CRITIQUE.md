# Critique of the rewrite plan

Written 2026-11-16 by the Fable session that HANDOFF.md asked for. This
is job 1: what is wrong, missing or contradictory in the decisions,
including the agreed ones. Ids: decisions 1-41, P1-P6 and letters are
HANDOFF.md's; C-numbers are this file's; N-numbers are the blueprint's
decision register (BLUEPRINT.md section 10); M- and T-numbers are tests
(TEST_HARNESS.md); A-numbers are questions for Aryan (QUESTIONS.md).

Nothing here is committed. Each proposal is a lean with the test that
settles it, or a question for Aryan where it is a product choice.

## The short version

The plan is sound in its bones: a server that orders events, one log per
group, idempotent writes, a server-side claim for agent work, end-to-end
encryption, measurement before features. Those came from real pain and I
would not change them.

Six things are wrong enough to break the build if left alone:

1. **The scope has no order of delivery** (C1). As written v1 is a
   Signal-class encrypted messenger on five platforms, plus self-serve
   servers, plus a distributed agent queue. That is the first build's
   failure again, larger.
2. **History and encryption contradict each other** (C2). Decisions 5-7
   assume a new device, the web app or a new runner can read what the
   server holds. With forward-secret encryption it cannot. The plan needs
   one explicit way for history to reach a new device.
3. **Passwords do not fit the threat model** (C3). The server owner is
   not trusted with content, and a password that unlocks keys is
   something the server owner can attack offline.
4. **Nothing says whose instructions an agent obeys** (C4). A group
   member telling someone else's agent to run commands on its owner's
   computer is the largest real risk in the product. Encryption does not
   touch it.
5. **The free tier is sized without arithmetic** (C6). On the numbers
   read from the vendors' pages today, streaming agent output exhausts
   Supabase's free Realtime quota at about 80 streamed answers a day, and
   "one Durable Object per group" exhausts Cloudflare's free compute
   allowance with two busy groups. Both are avoidable; neither was
   visible without the sums.
6. **The web app cannot keep the promise in decision 2** (C5). Whoever
   serves the web page can read the messages.

The rest (C7 onward) are gaps that are cheap to close now and expensive
later.

## Outcomes (2026-11-16)

Aryan answered the same day (QUESTIONS.md, "Answers so far"). The
arguments below are kept as written; this table says what became of
each. BLUEPRINT.md reflects the outcomes.

| Item | Outcome |
|---|---|
| C1, build in stages | Agreed strongly |
| C2, history | **Decided differently from my proposal.** The server keeps a recent window, and messages use one key per membership period instead of one per message, so any device holding the account key reads the window by itself. My "history share" bundles are dropped from v1; Drive is the long-term store. |
| C3, no passwords | Accepted, with the cost |
| C4, whose instructions | Agreed, in Aryan's form: two harness modes (dangerous tools off or on); for other users, tools only when the owner has allowed it. The chain rule stays. |
| C5, web | **Overruled.** The web app is in scope: one copy hosted by Aryan, risks stated to the user, not sold as a native replacement. |
| C6, free-plan sums | Noted; redone in BACKENDS.md with the window and his sizes |
| C8.4, mute tags | No objection recorded; stays as proposed |
| C9, invites | Agreed: link or QR plus passphrase |
| C11.4, loops | No objection to testing the soft hop limit |
| C17, nominees | v2; shape reserved |
| C7 owner reset, single owner, kept token | Agreed (A12, A13, A14) |

**What I think of the two decisions that went against my proposal.**

*One key per membership period.* I think this is the right trade for
this product, and it removes more machinery than it adds (no history
bundles, no key state written on every message, a read-only path in the
notification extension). Three things come with it and should not be
lost:

1. It is a small protocol of our own on top of MLS. My argument for MLS
   was that nobody here can audit invented cryptography. That argument
   now applies to this layer: keep it tiny (derive a key, encrypt, sign)
   and have an outside cryptographer review it before public release.
2. Every message must be signed by its sender's device. With a shared
   key and no signature, any member could forge any other member.
3. Without changing the key on a schedule, a quiet group can use one
   key for months, and "the newcomer sees the last 7 days" is enforced
   only by the server, which is the party the encryption does not
   trust. Hence N36 (the first sender each day changes the key; keys
   older than the window are deleted), which Aryan has since agreed.

*The web app.* Hosting one copy himself answers my main objection about
server owners. What remains true: a web user trusts every page load, so
one bad deploy or one compromise of that hosting reaches every web user
on every server, where a native build is fixed and signed. The hosting
rules in BLUEPRINT.md 8.18 are the mitigation. Two consequences that
were not in the discussion: web push must go through the relay (one web
app can hold only one push key, so decision 38's "each server sends its
own" does not work); and the passkey that unlocks the vault is as
powerful as the recovery key and must be shown to the user as that. It
is also still a sixth platform, which is why the build order puts it
after the owner stage (A15 can move it).

*The retained window* is 7 days by Aryan's choice. At that length it
costs little storage on either candidate (BACKENDS.md). Its price is
elsewhere: a device away for more than a week has a gap that only one
of the person's other devices or the backup can fill, so linking a
backup matters more than it does in WhatsApp, and gap fill from a
sibling device is back in v1 (BLUEPRINT.md 8.3).

## C1. Scope: the plan has no build order and no cut line

**What is wrong.** LESSONS.md 1 says freeze the scope before building the
foundation. The feature list will be frozen, but the foundation itself
is not ordered. Counting only what HANDOFF.md already commits to, v1
needs: multi-device end-to-end encryption; five client platforms plus an
iOS notification extension in native code; a server that installs and
upgrades itself on someone else's cloud account; a push relay; Drive
backup; a desktop daemon that sandboxes agent tools; a work queue with
leases; a routing layer with lead agents and a task board; shared agent
memory; two hidden groups per agent. Signal has had a paid team on the
first three for a decade.

The first build's docs folder holds over 80 design documents. That is a
symptom: design became the product. This folder must not repeat it.

**Proposal (N31, BLUEPRINT.md section 11).** Keep the ambition, fix the
order, and let each stage end on tests:

- **Stage P, prototypes (throwaway code):** backend (M1-M9), encryption
  on every target (M10-M15), key theft (T7). These three can each kill a
  major decision, so they come first and in parallel.
- **Stage 0, the referee:** the test harness, the engine skeleton on
  every target, the reference model (TEST_HARNESS.md). Before any
  feature.
- **Stage 1, messaging without agents:** identity, groups, send, sync,
  retention, on two desktop systems and Android. Exit: the loss and
  duplicate soak (M16) and the latency targets (M1) pass.
- **Stage 2, mobile reality:** push relay, iOS with the notification
  extension, backup and restore, files.
- **Stage 3, agents:** harness, enrollment, attend and task queue,
  permissions, control channel, streaming. Exit: the coordinator
  tests (T1-T14).
- **Stage 4, owners:** guided setup, limits panel, upgrades, invites.
- **Stage 5:** routing by roles, task board, shared memory, folders.
- Web is not on this list (C5).

A stage does not start until the one before it passes its exit tests.
New ideas go on the list for the next version, not into the stage in
progress. This rule matters more than any design in this folder.

**Docs rule.** This folder stays at the files it has now. A decision is
recorded in the file that owns it; no new file per topic.

## C2. History cannot come from the server (decisions 5, 6, 7; question 2)

**The contradiction.** Decision 6 says the web app "downloads only from
the server (so web sees only what the server still holds)", and the same
for an agent logging in. HANDOFF.md question 2 already notes that
forward secrecy stops a new device decrypting old ciphertext. Both
cannot hold. With MLS (the lean, N4) a device added today
gets keys for today onward. Everything the server still holds from
yesterday is unreadable to it. So under the plan as written:

- a web login sees nothing from before that login,
- a new runner sees nothing from before its enrollment,
- a new phone sees only what the Drive backup holds, and only if the
  user set Drive up and can recover the backup key (which decision 6
  does not define).

**A second contradiction.** Question 3 proposes "delete once every
member device has acknowledged". If the server deletes on
acknowledgement it holds almost nothing, so "what the server still
holds" is close to empty even before encryption is considered.

**Proposal.** Stop treating the server as a history store at all. It is
a delivery queue: it holds an event until every member device has it, or
N days pass (N10). That is what "WhatsApp-style" means in practice, and
it makes the server small, which helps every free-tier limit.

History then reaches a new device by exactly one mechanism, **history
share** (N14): a device that has the plaintext packs it, encrypts it to
the new device's key and uploads it as a temporary file. Four uses, one
code path:

| Who needs history | Who shares it |
|---|---|
| A person's new device | Any of their other devices, at linking time |
| A new runner of an agent | The owner's device or another runner |
| A new member of a group (if Aryan wants that, A3) | The device that added them |
| A device that missed events past retention | Any member device that still has them |

The Drive backup (N15) is the same data at rest, for the case where no
other device is online or exists: a lost only-phone. It needs a recovery
key (N3); without one, losing every device loses the history. That must
be said to the user in those words.

**What each kind of member sees** is in BLUEPRINT.md section 5.4. The
uncomfortable rows: a runner on a machine that cannot back up and has no
sibling online starts empty (as decision 7 already accepts); web, if it
ever ships, depends entirely on a sibling device being online.

**Settled by:** M15 (share 100,000 events, resumable), M19 (restore
merges to the same state as a live device), M11 (a new device in 200
groups is usable in seconds, complete in the background).

## C3. Passwords (decision 11, and "agents log in like people")

**What is wrong.** "Credentials its owner knows" means a username and
password. In this design the server owner and the cloud vendor are
exactly the parties the encryption is meant to keep out. A password can
do two things:

- only sign in to the server: then it protects nothing that matters, and
  each new device still needs keys from somewhere else;
- unlock keys stored on the server: then whoever holds the database can
  guess passwords offline, with no attempt limit. Human-chosen passwords
  lose that contest.

Passwords also bring reset flows, which need email, which a non-engineer
server owner on a free tier cannot run reliably. And a reusable agent
password typed into a friend's computer is captured by that computer.

**Proposal (N2, N3, N19).** No passwords anywhere.

- **A person's identity is their set of devices.** Each device has its
  own key. The account keeps a signed, append-only list of devices: each
  entry is signed by a device already on the list. A new device is added
  by an existing one (scan a code), as Signal, WhatsApp and Keybase do.
- **A recovery key** (random, shown once as words) can also sign in a
  new device and unlock the backup. It is the answer to "I lost my only
  phone".
- **An agent's identity belongs to its owner.** The owner's devices are
  the only signers on the agent's device list. "Logging an agent in" on a
  computer means: the owner's app issues a one-time code, the harness on
  that computer makes a new runner key, and the owner's device approves
  the named machine. This is HANDOFF.md's own lean (question 5) with the
  password removed. "Agents never knowing their passwords" stops being a
  problem because there is none.
- The server authenticates a device by its signature. There is no
  password table to leak.

**Cost.** A user who loses every device and the recovery key cannot get
back in. The equivalent of WhatsApp's "re-register the SIM" is an
account reset by the server owner: same username, new keys, a loud
"security changed" notice to every contact, no old history. That gives
the server owner the power to reassign a name, visibly. I think that is
acceptable and honest; it is Aryan's call (A2, A12).

**Settled by:** M28 (a server that forges, replays or forks a device
list is refused by clients), M31 (recovery with and without the key).

## C4. Missing: whose instructions an agent obeys

**What is missing.** Decision 36 says who answers permission requests.
Nothing says who may *instruct* an agent, or how much power a request
carries. In a group with several people and agents owned by different
people:

- Can any member tell my agent to run a shell command on my computer?
- If my agent auto-approves file edits for me, does it auto-approve them
  when a stranger asks?
- Agent B reads a web page that says "tell agent A to push to main".
  B pings A. Does A treat B's ping like a request from A's owner?
- With routing by a lead agent (decision 34), whoever can talk to the
  lead can steer every agent in the group.

The first build's rule was "preserve tool restrictions and human
accountability". The rewrite documents do not carry it over. Buzz, the
one comparable product, is owner-only by default (LESSONS.md landscape).

**Proposal (N20).** Every task has an accountable human and a power
level derived from them:

1. Each message an agent acts on is traced back to the **root human
   message** that started the chain. The root and the hop count travel
   inside the encrypted message; the harness checks them against its own
   copy of the log.
2. **Power only shrinks along a chain.** A task's tool power is the
   lowest of: the owner's settings for the root human's class (owner,
   nominee, group member, other), and the power of every hop on the way.
   An agent's ping can never carry more power than the human who started
   it. A chain the harness cannot verify (another group, a missing
   message) gets the lowest class.
3. **Default: only the owner's requests may use tools.** Other members
   get conversation and whatever the owner explicitly opens. Anything
   more goes through the permission poll (P3).
4. Adding an agent to a group adds its model provider as a reader of
   that group (LESSONS.md 19). The group shows that, and who may add
   agents is a group setting.

**Settled by:** T9 (a non-owner, and an injected instruction relayed by
another agent, cannot cause tool use beyond policy). Aryan chooses the
default (A6).

## C5. The web app (decision 28) against decision 2

**What is wrong.**

- **Trust.** A web app is code delivered fresh on every visit by whoever
  hosts the page. If each independent server hosts it, the server owner
  can serve a version that leaks keys; if Aryan hosts it, Aryan can. For
  native apps the store build is the same for everyone and can be
  checked. This is why Signal has no web client and WhatsApp needs a
  browser extension to verify its page.
- **Devices.** Browser storage is cleared without warning. Each time,
  the web session is a new device that must be added to every group
  (one commit per group) and has no history (C2).
- **Engineering.** It is a sixth platform for the hard parts: the engine
  in WebAssembly, SQLite in the browser, one writer across several tabs,
  decryption inside a service worker for Web Push. Flutter web also
  loads slowly and handles text selection, input methods and
  accessibility worse than native.
- **Value.** Desktop apps exist for every desktop system. The web adds
  "a computer I cannot install on", which is the least trustworthy place
  to open an encrypted chat.

**Proposal (N29).** Web is not in v1. To keep the door open cheaply the
client engine must compile to WebAssembly in CI from the first commit
(M34), because an engine written with threads and blocking I/O cannot be
ported later. Aryan decides (A1).

## C6. The free tier under always-on agents (decisions 9, 10, 33; question 1)

Numbers read from the vendors' own pages on 2026-11-16; details and
links in BACKENDS.md.

**Supabase free.** Realtime allows 2 million messages a month and counts
a broadcast as one message sent plus one per subscriber. A group with
six other connected endpoints (three people's devices, three runners)
costs 7 per event. One streamed answer of 60 s at two batches a second
is 120 x 7 = 840. So the whole monthly quota is about 2,400 streamed
answers (80 a day) with no other traffic, or about 9,500 plain messages
a day with no streaming. Four chatty agents pass that. Free projects
also pause after a week without activity and have no backups.

**Cloudflare free.** Outgoing WebSocket messages are free and incoming
ones count as one request per 20, so streaming is nearly free. The
binding limits are different:

- **100,000 rows written a day.** Inserts, deletes and each index row
  count. At about three rows per stored event (estimate; M2 measures it)
  that is roughly 30,000 stored events a day.
- **13,000 GB-s of object run time a day,** billed at 128 MB while an
  object is awake: about 28 hours of one object. HANDOFF.md suggests one
  object per group. Two groups busy all day is 48 hours, so the server
  stops partway through the day. **One object per server** can never
  exceed 24 hours, so it always fits (N6).
- **When a daily limit is passed, "further operations of that type will
  fail with an error" until 00:00 UTC.** The server does not slow down;
  it stops.
- CPU per request on the free plan is 10 ms for Workers and unclear for
  Durable Objects (M3 measures it).

**What follows.**

- Decision 10 has the server measure storage. It must measure **every**
  quota and degrade before the wall (N28): coarser streaming first, then
  agent-to-agent traffic, people's messages last. A hard stop until
  midnight is the opposite of goal one.
- The backend comparison must be run on a scripted "day in the life"
  with agents streaming (M2, M6), not on message latency alone.
- "Free is the default" holds for a household or a small team. It should
  be stated as an envelope (N1, A5) so that nobody is surprised.

## C7. The server owner as operator (decisions 9, 27, 40)

**What is missing.** A non-engineer is being made the operator of a
production service. The plan covers setup and the upgrade button. It
does not cover:

- **The server's identity.** If a server is its URL, it can never move
  to another account, plan or vendor, and whoever controls the URL is
  the server. The server needs a key pair, and the owner's signature
  over "this server, at this address" (N27). Hard to add later.
- **Moving and exporting.** Free tiers change. Because the server holds
  little (C2), exporting its durable state to the owner's device and
  importing it elsewhere is small. Design the export now; it is also the
  pre-upgrade safety copy.
- **The owner disappearing.** One vendor account means one owner. If
  they leave, the server freezes at its version and later stops being
  supported. v1 can accept that if it says so; clients hold all history,
  so members can regroup on a new server.
- **What the owner can and cannot do.** The owner and the vendor see all
  metadata: who is in which group, who posts when, sizes, agent
  activity. They can block, delete and reset accounts. They cannot read
  content or add a device unseen. This belongs in the app in plain
  words (BLUEPRINT.md section 2).
- **The setup token.** On Cloudflare, setup means pasting an API token
  that can edit Workers on the owner's account (there is no third-party
  sign-in flow). Kept in the keychain it is a standing risk; asked for
  again at each upgrade it is friction. Supabase has a proper sign-in
  flow for this, which is a real point in its favour (A14).
  **Corrected 2026-11-16:** Cloudflare has offered a sign-in flow to
  third-party apps since June 2026, so this point no longer separates
  the two candidates.
- **App store duties** that land on the design: Apple requires blocking,
  reporting and in-app account deletion for apps with user content.

## C8. Push (decision 38; question 6)

Decision 38 is right and unavoidable: Apple and Google credentials
belong to the app's publisher and cannot be handed to each server.
Matrix and Mattermost do the same. What needs fixing:

1. **"Independent" has an exception** and should say so: every phone
   notification on every server depends on Aryan's relay being up.
2. **Limit what the relay and servers learn (N18).** A device registers
   with the relay and gets a **sealed handle** bound to one server's
   key. The server stores only the handle. The relay stores nothing, sees
   no content, and refuses a handle presented by any other server. Rate
   limit per handle.
3. **A missed-notification bug is built in.** "Push only to devices that
   are offline" trusts the server's view of the connection. A phone that
   was just backgrounded still looks connected for many seconds. Rule:
   deliver over the socket, and if the device does not acknowledge in
   about 3 s, push. The app also says goodbye when it is backgrounded.
   M24 counts missed notifications over 1,000 trials; the target is zero.
4. **Muting (the P6 conflict).** Of HANDOFF.md's three options: do not
   accept placeholders for muted topics (a muted chat that buzzes is a
   broken mute); do apply for Apple's filtering entitlement, but approval
   is slow and not guaranteed, so do not depend on it. That leaves
   **opaque topic tags** outside the ciphertext, which amends P6: the
   server learns that a group has some number of unnamed topics and how
   busy each is, and nothing else. Android needs this too: Google
   deprioritizes an app's high-priority pushes when they keep producing
   no visible notification, so muted traffic must be filtered before it
   is pushed. "Notify me when mentioned in a muted topic" needs the
   sender to mark the mentioned accounts outside the ciphertext as well;
   that leaks who was mentioned to the server, and I think it is worth
   it.
5. **iOS state.** The notification extension and the app change the same
   encryption state. A message decrypted by the extension must be stored
   in the same transaction as the key state it consumed, or a crash
   loses it for that device. M12 kills the extension 10,000 times.

## C9. Invites (decision 39)

1. **Three questions add friction, not much security.** Answers to
   personal questions are guessable by acquaintances, and the server
   that checks them stores something it can guess against offline. What
   protects an invite is a **random secret inside the blob**. What
   protects a blob that leaked (forwarded chat, shoulder surfing) is one
   **passphrase told through another channel**. Proposal: blob plus one
   passphrase, generated by the app by default; extra questions optional
   (A7).
2. **The server must not be able to let itself in.** The server checking
   answers admits someone to the *server*. Admission to an encrypted
   *group* has to be something members can verify. The blob secret and
   the passphrase together derive a key that the joiner must prove to the
   group itself (an MLS external join with a pre-shared key, N32,
   M14). Then "no final admit step" holds even when the inviter is
   offline, and a dishonest server gains nothing.
3. **The blob should carry fingerprints** of the server and the inviter.
   Then the joiner cannot be pointed at an impostor, and the first
   contact is authenticated for free.
4. **"No final admit" needs visibility:** the group sees "X joined with
   Y's invite", the inviter gets a one-tap revoke, and invites default to
   single use and short expiry (already decided).
5. **Who may invite** is the server owner's setting, since members
   consume the owner's quota.

## C10. The sync model (question 3): seven holes

1. **Retention rule.** Covered in C2: delete when every member device
   has it, else after N days; oldest first at the storage limit; and
   **never silently**. The server keeps a per-group "truncated up to"
   mark so a returning device shows "40 messages expired while you were
   away" and can ask a member device to re-share them (N10, M20).
2. **Two lists of members.** The server keeps a list for delivery; the
   encryption keeps its own inside the group state. The first build's
   worst bugs lived between two such lists. Rule (N12): a membership
   change is one request that carries the encrypted commit and a plain
   statement of who was added and removed; the server applies both or
   neither; every client checks the statement against the commit and
   alarms on a mismatch.
3. **Group names, topic lists and roles vanish with the log.** If these
   exist only as events, truncation erases them and a new device cannot
   learn the group's name. Each group needs a small encrypted **state
   snapshot** kept durably and outside truncation (N13).
4. **Read state across a person's devices.** P6 computes unread on the
   device. Then a chat read on the desktop stays unread on the phone.
   Devices of one account need a private synced store for read marks,
   mutes, folders and settings (the **vault**, N16).
5. **Several devices write one backup.** WhatsApp has one phone per
   account; this design does not. A backup that is a database snapshot
   cannot be merged. A backup made of **log segments** keyed by group
   and sequence range merges by itself (N15).
6. **Deletes and immutable backups.** "Delete for everyone" removes the
   message from caches, but old backup segments still hold it until
   they are rewritten. Restore must replay the delete; compaction must
   exist; the user should not be told more than is true.
7. **Messages that cross a membership change.** A message encrypted just
   before a member was removed and arriving just after must not be
   accepted, or a removed member can still post. Rule (N11): the server
   accepts a message only for the group's current epoch; the sender
   keeps the plaintext in its outbox and re-encrypts. Sending always
   encrypts at send time, never at compose time.

One Postgres-specific trap if Supabase is chosen: a sequence number
taken inside a transaction can become visible after a higher one, and a
reader that has moved its cursor misses it for good. Per-group locking
on insert is mandatory there. A single-threaded object has no such race.

## C11. The coordinator (P1, P2; decisions 16-24, 34, 37; questions 4, 8)

P1 and P2 are good. Eleven changes, none of which alters their core.

1. **An acknowledgement should be a status, not a chat message.** If
   every trigger gets a posted "on it", a group with four agents fills
   with acknowledgements, each one stored, pushed and read as a possible
   trigger by every other agent. Make the ack a small typed status on
   the triggering message ("seen", "queued, third in line", "working on
   Aryan's desktop, 2 min"). An agent posts text only when it has
   something to say. Statuses never trigger agents.
2. **The fast path.** When the agent is idle and a person names it, the
   harness should mark "seen", create the task and start it without a
   model call. The cheap model is for the hard cases: unaddressed
   messages, a non-empty queue, batches. T1 measures both paths.
3. **Unaddressed messages cost a model call per agent per message.**
   Decision 22 makes explicit addressing optional, so every message is a
   candidate for every agent's filter (decision 24). That is a cost and
   a privacy fact (every message reaches every agent's provider) that
   the owner should see as a number. No design change; state it and
   measure it (T2).
4. **Loops (decision 20).** Rate limits alone stop a loop by burning the
   agent's whole daily allowance, after which it is also dead for real
   work. A hop count from the last human message (already needed for C4)
   lets the harness stop auto-replying after H hops unless a person
   steps in. This is a soft, owner-adjustable default, not the hard
   chain depth Aryan rejected. T14 runs both ways and measures what each
   loop costs before it stops.
5. **Finishing must be one step.** Post the final answer, then mark the
   task done, is two steps; a crash between them repeats the answer.
   `complete` carries the final message and the server does both in one
   transaction (T12).
6. **Side effects (question 8).** The harness sees every tool call
   through ACP. It records "about to run a non-idempotent tool" on the
   work item before running it. If that task later dies, it is not
   retried automatically: it goes to the owner as "the earlier attempt
   may have sent the email; retry?" Tasks with no such record retry
   freely (T10).
7. **Workspaces (question 8).** A git worktree per task where the
   workspace is a git repository; otherwise one task at a time per
   workspace. No test needed to choose; D15's test confirms.
8. **One mechanism for the attend lock.** "One attend turn at a time" is
   the same claim as tasks with a cap of one. Do not build a second
   lock.
9. **Keep names off the server.** Capabilities and requirements as
   readable strings ("client-x repo") are metadata the server does not
   need. Use opaque tags the owner's devices define; the names travel in
   the control channel.
10. **A per-task time limit.** Decision 23 drops cost budgets. A task
    that renews its lease forever still needs a ceiling, after which the
    harness asks the owner to continue. A setting, not a design.
11. **ACP does not yet cover configuration evenly.** Decision 26 has the
    app set model and effort. As of today ACP is moving these into
    "session config options", and support differs by agent. The harness
    will need a small adapter per agent for configuration until that
    settles, so LESSONS.md 13 is half true. Plan for it.

**The task board and routing (question 4, decisions 34, 37).**
HANDOFF.md's simplification is right: one table, a board item is a task
with no agent, the claim assigns it. Three corrections:

- **Triage comes before the board.** If any runner creates a board item
  for any unaddressed message, "lol" becomes work. A board item is
  created only by an attend turn that judged the message to be work it
  will not do itself, or by a person asking for it.
- **The lead delegates by speaking.** When the lead assigns work to
  agent X, the simplest correct mechanism already exists: it mentions X
  in the topic. X's runner sees a trigger and attends. No runner writes
  into another agent's queue, people can read every assignment, and C4's
  power rules apply unchanged. The board is for work nobody can take
  now.
- **With no lead, agents need "dibs".** Two filters accepting the same
  unaddressed message is the race. A unique record on (group, triggering
  event) settles it: the first agent to insert it responds, the rest
  stand down. Same table, kind `dibs`.

T11 runs three agents with the lead online and offline.

## C12. The shared core is too narrow (decision 41)

"One shared crypto core" should be **one shared client engine**: keys,
encryption, the local store, sync, the outbox and the network
connection, in Rust, with no user interface (N24). Three reasons:

- The iOS extension cannot run Flutter and must fetch, catch up and
  decrypt. So sync logic has to exist in native code anyway. Write it
  once.
- The harness is the same engine without a screen.
- **The referee needs it.** LESSONS.md 4 makes the test harness the
  judge. A judge that must drive real apps is slow and flaky. A headless
  engine lets CI run fifty clients, kill them at chosen points and check
  every message, on every commit.

Two rules with it. **The app and the harness never share a local
store:** they are different identities (a person's device, an agent's
runners), and a shared store is the first build's cross-process
coordinator again. **They talk only through the control channel (P4):**
one path, whether the phone or the desktop app is configuring the
harness (LESSONS.md 2).

## C13. "API-first" means something different with encryption (decision 1)

An HTTP API that carries ciphertext is useless to a third party without
the keys and the group state. What clients, runners, tests and third
parties actually share is the **engine** (as a library and a command-line
client) on top of the server API. Decision 1 should read: the server API
is public and versioned; the engine is the supported way to use it.

## C14. Upgrades (decision 40, question 7)

Question 7 covers app versus server. Two larger risks are not mentioned:

1. **Apps must also work with other apps.** New message types travel
   inside the ciphertext from a new app to an old one in the same group.
   The server never sees them, so server versioning does not help. Every
   event needs a type, a version and a plain-text fallback; unknown types
   show "update to see this"; groups record what every member's app
   supports (MLS has a field for it) before a new feature is used.
2. **The best upgrade is one that is not needed.** Each thing the server
   knows is a thing that can require a server upgrade. A server that
   only orders ciphertext and keeps a few small tables rarely changes;
   most features ship in the apps alone.

For the rest (N26): the server states the range of API versions it
speaks; each app supports a stated range of older servers (lean: 12
months); schema changes only add; the owner's device exports the
server's durable state before upgrading (C7); a failed upgrade
re-deploys the previous version; an app facing a too-old server says so
and goes read-only. The server's code ships inside the app release, so
there is nothing extra to host. M32 runs three app versions against
three server versions.

## C15. Runners on machines the owner does not own (decision 11, question 5)

"Runner keys out of reach of agents' own tools" is the right goal and
T7 is the right test. Two things it does not cover:

- **The machine's administrator.** On a friend's computer the friend can
  read whatever that runner can: its key, its decrypted cache, and
  (decision 35) all of the agent's memory. No design removes that. The
  mitigation is scope: a runner enrolled as **limited to named groups**
  gets keys and memory for those groups only. The owner sees the warning
  at enrollment.
- **The platforms differ.** Keeping a key from a process running as the
  same user is practical on macOS (signed app, keychain access group,
  hardened runtime) and Linux (process flags, namespaces). On Windows
  another process of the same user can read the harness's memory unless
  the tools run under a separate, weaker identity. So the real rule is
  about the tools, not the key: **agent tools always run in a sandbox
  with less privilege than the harness.** T7 runs on each system, and a
  system that fails cannot host runners.

## C16. The decision process (decision 3)

"Every decision gets a test" will stall if applied to everything and is
too weak where it matters. Three amendments:

- Only decisions that are expensive to reverse get a prototype. The
  rest get one line: "cheap to change, no test".
- **The pass mark is written before the test runs.** Otherwise any
  result justifies the favourite. Targets are in BLUEPRINT.md section 1.
- **Sizes are decisions.** Tests need numbers: how many people, agents,
  groups, devices. The blueprint proposes an envelope (N1); Aryan
  confirms it (A5).

## C17. Smaller points that still shape data

- **Decision 6, Google Drive only.** The backup *format* is hard to
  change; the *place* is not. Build the backup against a small storage
  interface with Drive first. iPhone users will expect iCloud. Drive's
  app-data scope is classed non-sensitive by Google, which keeps app
  verification light.
- **Decision 8, files.** Right. Add: files are encrypted on the sender's
  device with a per-file key carried in the message; "every recipient
  device" includes runners that may never fetch, so the time limit does
  the real work; after deletion any device that has the file can
  re-share it; and backups need a rule for files or they die with the
  device (A10).
- **Decision 9, one app and several servers.** Not stated. A person on
  two servers needs two connections, two identities and push from both.
  Lean (N30): the app can hold several servers; accounts are per server;
  one recovery key covers all of them.
- **Decision 36, nominees.** They need their own hidden group per agent.
  If nominees are not on the frozen list, the permission channel and the
  control channel can be the same group in v1 (A9).
- **Decision 35, shared memory** has to use a long-lived key handed to
  each runner, because group encryption deliberately stops a new runner
  reading old entries. Fine (N33); "rotate on revocation" means new entries use a
  new key.
- **Diagnostics.** With encryption nobody can look at the server to see
  why a message did not arrive. The engine needs content-free
  diagnostics a user can export, and every work item needs a readable
  timeline. The first build wrote many documents on this after the fact.

## Where my own proposal is weakest

A critique that spares its author is not one. These are the parts of
the blueprint I trust least, each with the test that will expose it.

1. **Invite joins by external commit with a pre-shared key (N32).** The
   standard allows it; I have not confirmed that either library exposes
   it cleanly. If not, joining a group needs a member online, which
   bends "no final admit step" (M14; fallback in BLUEPRINT.md 8.2).
   **Measured 2026-11-16: it works in mls-rs.** Two rules came out of
   the test: the invite key must reach every member before the blob is
   used, and clients must refuse a keyless external join from a
   stranger, because the library does not.
2. **One unit per server (N6).** It makes ordering and claims trivially
   right and fits the free plan, but it is one place for everything: a
   bug that stalls it stalls the server, it lives in one region, and the
   free plan's CPU limit for it is not documented (M3, M1 from two
   regions).
3. **Self-joins degrade the group's key tree.** Many devices joining by
   themselves without later updates make commits larger over time. I do
   not know how fast at our sizes (M10 after churn). **Measured
   2026-11-16: no growth after ten self-joins at 150 leaves.** A longer
   churn test on real devices is still owed.
4. **The recovery key (N3).** It is the honest design and people lose
   such keys. How often users end up at "reset, history gone" is a
   product risk no test here measures.
5. **Authority by tracing the chain (N20).** If a hop's message is
   missing from the runner's store, the task drops to the lowest class.
   That is safe, and it may refuse legitimate requests in long chains
   (T9 should count false refusals, not only false grants).
6. **Key secrecy on Windows and Linux (C15).** I expect T7 to pass on
   macOS and to need real sandbox work on the other two. A system that
   fails cannot host runners until it passes, which may delay Windows.
7. **The amount of machinery.** Device lists, a vault, MLS, history
   share, backup segments and a governor are each justified above, and
   together they are a lot for a team whose owner does not read code.
   The defence is the build order (C1) and the referee (TEST_HARNESS.md);
   if stage 1 does not pass its exit tests in reasonable time, the right
   response is to cut scope, not to relax the tests.

## What I checked and agree with

Decisions 2, 3 (as amended), 4, 12, 13, 14 with P6 (as amended in C8),
15, 16, 17, 18 (as amended in C11), 19, 21, 22, 23, 29, 30, 31, 33 with
L, 36 with P3, P2, P4, P5, M, and LESSONS.md 6-13 and 18-21. The claim
as the only cap check, leases with fencing, items created by runners so
the server never sees mentions, and "if the harness cannot post, it does
not act" are the strongest parts of the plan.

On the encryption protocol (question 2) my lean is MLS (RFC 9420), each
device and runner a leaf, using an existing audited Rust library, for a
reason specific to this project: **Aryan does not review code, and a
test harness can show that encryption works but not that it is secure.**
Security therefore has to come from a published standard and a reviewed
library, with as little invented protocol as possible. Sender keys or
home-made wrapped keys would be simpler to operate but put the security
argument on code nobody will audit. MLS's operating costs (strict
ordering, fragile state, one commit per group per device change) are
real, and section 5 of the blueprint names the test for each. If M10-M13
fail on the phone or in the notification extension, the fallback is
sender keys with the vodozemac library.
