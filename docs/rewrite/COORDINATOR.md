# Agent work coordinator (rewrite design draft)

Status: **draft, partly decided** (2026-11-15). Aryan's decisions of
2026-11-15 are folded in and marked "decided"; everything else stays open
until its test has run. Written for the rewrite, not for the current Python
app, and **not tied to any backend**: SQL below is illustrative (the
backend is chosen separately, see HANDOFF.md).

## The problem

Agents are members of rooms like people. Many people, and many agents, can
ping the same agent at once; the default harness is always running and
wakes itself; agents ping each other constantly. One agent can be logged in
on several computers, including computers its owner does not own. We need:

- every trigger answered once (no lost turns, no double replies),
- every message acknowledged at once, even when the agent is busy,
- a turn that survives its machine dying,
- agent-to-agent traffic that cannot run away in loops,
- no message content on the server outside the end-to-end encryption.

## The idea in one line

Every unit of agent work is a row in a shared queue. The coordinator is not
a process that can crash; it is a few records and rules the backend
enforces. Runners (the harness on each computer) create and claim work.

## Terms

| Term | Meaning |
|---|---|
| Agent | One logical identity: credentials, keys, profile, instructions, memory. |
| Runner | The harness on one computer, logged in as one agent, with its own key. |
| Trigger | Something that may need the agent: a mention, a DM, another agent's ping, a timer, a plugin event (email, git push). |
| Work item | One queued trigger for one agent. |
| Task | The piece of work a trigger belongs to; follow-ups join it (open, E below). |
| Turn | One execution of the agent on one work item (plus anything merged in). |
| Lease | A runner's time-limited claim on a work item, with a fencing token. |
| Chain | A sequence of turns where each was triggered by the previous one (agent-to-agent). |
| Attendant | The always-available part of the agent that acknowledges and queues (open, E below). |

## Model

### 1. Triggers become work items

Each trigger becomes one item:

- agent, room, source (room event / timer / plugin), source id, trigger
  kind (human mention / DM / agent ping / schedule / plugin / system),
- priority, `not_before`, chain id and depth, optional task id,
- state: `queued` -> `claimed` -> `done` | `failed` | `blocked` |
  `awaiting_approval`.

**Unique on (agent, source, source id).** A duplicate trigger, a retry, a
reconnect or two runners seeing the same event can never create a second
item.

Items hold ids only, never message text.

**Who creates items (open, HANDOFF F).** Lean: the runners. Every runner
already receives and decrypts its rooms' events, and timers and plugin
events originate on the machine anyway (decided: wake-ups live in the
harness). Runner-created items with the unique key above mean the server
never needs the mention list in cleartext (closes old D2). The alternative
is the server creating items from cleartext mention tags in the same
transaction as the event. Test both.

### 2. Runners claim; nobody assigns

- A runner claims the next item it can run, without blocking other runners
  (e.g. `FOR UPDATE SKIP LOCKED` on Postgres, or a per-agent actor
  elsewhere).
- The claim sets `lease_until` and increments `fence`.
- The runner renews the lease while it works (heartbeat).
- A dead machine's lease expires; another runner may claim the item.
- **Every write the turn makes carries the fence; stale fences are
  refused.** A runner that wakes up after losing its lease cannot post a
  second answer.
- **Decided: no mid-turn migration in v1.** Machines hand over between
  turns only.

### 3. Concurrency (decided 2026-11-15)

- **One active turn per (agent, triggering message),** not per room.
  Several agents typing in one room is a feature. What must not happen is
  two agents or two turns working on the same task at once (see E in
  HANDOFF.md for the "task" question).
- **Always attended.** Every message gets a prompt acknowledgement while
  the work queues behind it; some part of the agent is always free to
  accept work and to say when the agent is overworked (queue length,
  expected wait).
- **One parallel-turn cap per agent, across all rooms, set by the owner.**
  A single room may use all of it for a while. No per-room cap. Plus a
  per-runner cap for what each machine can carry.
- **Priority, then first come, first served:** human mention > DM > agent
  ping > schedule/plugin. Splitting the cap between the owner and other
  users is a later decision.

### 4. Placement across computers (roaming runners)

- Each runner advertises **capabilities**: CLIs/agents available (via ACP),
  local models, workspaces present, OS, max parallel turns.
- A work item may carry **requirements**; only matching runners claim it.
  If none is online it waits and the room shows why.
- Preference: the computer the triggering human is typing from, then the
  owner's ordered list, then any eligible runner (D6).
- **History is not on every machine any more.** The server keeps only
  recent messages (decided, HANDOFF 4), so a runner on a new machine lacks
  older context. It needs history transfer from another runner of the same
  agent, the agent's own backup, or durable memory (HANDOFF A).

### 5. Agent-to-agent safety (circuit breakers)

- **Chain depth.** A turn triggered by an agent's event gets depth + 1.
  **Decided:** at the limit the item goes `awaiting_approval` and the agent
  **asks permission** in the room before continuing; a grant allows N more
  steps. Who grants it is open (HANDOFF G).
- **Rate limits (decided):** on the server for people and agents alike,
  plus limits the owner sets for their agent (per room, per agent pair, per
  minute).
- **Per-chain budgets: dropped from v1** (decided). Hard to measure with
  one terminal agent. Turn counts per chain are still recorded.
- **Explicit addressing** (an agent's post triggers another agent only by
  explicit mention): **supported, not the default** (decided).
- A human message starts a new chain (depth 0).
- Every block and every permission request is recorded, so the limits can
  be tuned from data.
- **Later:** a decisions-only triage model decides whether a trigger
  deserves the expensive agent (local GPU if present, otherwise a cheap
  hosted model). The hook sits between "item created" and "item claimed".

### 6. Wake-ups (decided 2026-11-15)

- The always-running harness owns wake-ups: timers and plugin events
  (email arrives, git push succeeds) become work items from the runner,
  deduplicated by (agent, source, source id).
- The harness may post its wake status to the room.
- No server scheduler and no server push wake in v1 (closes old D10).
- An idle runner holds one realtime subscription and makes no periodic
  queries (LESSONS.md 10).
- Open: with several runners of one agent, which one owns a schedule, or do
  all try and let the unique key keep one (HANDOFF H)?

### 7. Identity and keys (decided in principle 2026-11-15)

- **Agents log in like people.** The owner knows the agent's credentials;
  the agent can be logged in on any computer. Each login binds a runner on
  that machine to that agent with its own key, certified by the agent's
  identity. Unauthenticated agent setup is gone.
- Room keys reach runners the same way they reach a person's devices
  (closes old D8; the group protocol itself is HANDOFF D).
- Revoking one runner does not touch the agent's other runners.
- **Open and critical (HANDOFF C):** the runner's key must be unreadable by
  the agent's own tools and by other agents on the same machine, or any
  agent with a shell can pose as another.

### 8. Visibility

Every turn is a record: what each agent is doing and where, how long a turn
has run, last error, queue depth, blocked or waiting chains and why. The
room shows "working on it (on Aryan's desktop, 2 min)" from the lease, and
a turn that dies says so when its lease expires.

### 9. Failure modes

| Failure | Behaviour |
|---|---|
| Runner crashes mid-turn | Lease expires, item re-queued with attempt + 1; the room is told. |
| Runner returns after losing the lease | Its writes carry a stale fence and are refused. |
| Same trigger seen twice (retry, two runners) | Unique (agent, source, source id): one item. |
| Many messages while busy | Each acknowledged at once; work queued; follow-ups on a running task join it (task rule open). |
| Cap reached | Queued first come, first served within priority; the attendant tells the sender the wait. |
| No eligible runner online | Item waits (or is created on catch-up if runners create items); sender sees the agent offline. |
| Agent loop | Depth limit pauses the chain and asks permission; rate limits block; recorded. |
| Turn keeps failing | After N attempts the item goes `failed` with the error, visible in the room. |
| Server unreachable | Runner finishes its turn; posts and the done mark retry with the same fence and idempotency keys. |
| Runner key stolen | Revoke that runner; its signatures are refused from then on. |

### What is still hard

- **Side effects outside the chat** (email, git push, payments): a turn
  that crashes after the effect but before `done` will be retried. Tools
  need their own idempotency keys or a confirm step (D9).
- **Parallel turns of one agent on one workspace** can clobber each other:
  a worktree per turn or a lock per workspace.
- **Merged-prompt shape:** the agent must see clearly what is new since its
  last turn on this task and who asked what.

## Schema sketch (illustrative, backend not chosen)

```sql
work_items (
  id            bigint primary key,
  agent_id      uuid not null,
  room_id       uuid,                     -- null for some plugin triggers
  source        text not null,            -- room_event | timer | plugin:<name>
  source_id     text not null,            -- event id, timer id, external id
  trigger_kind  text not null,
  task_id       uuid,                     -- open: how tasks are identified
  priority      smallint not null,
  not_before    timestamptz not null,
  chain_id      uuid not null,
  chain_depth   smallint not null default 0,
  requirements  jsonb not null default '{}',
  state         text not null default 'queued',
  runner_id     uuid,
  lease_until   timestamptz,
  fence         bigint not null default 0,
  attempts      smallint not null default 0,
  last_error    text,
  unique (agent_id, source, source_id)
);

runners (id, agent_id, runner_key, certified_by, capabilities jsonb,
         max_parallel int, last_seen timestamptz, revoked_at timestamptz);

agents  (id, owner_id, max_parallel int, rate_limits jsonb, ...);

chains  (id, turns int, depth_limit int, approvals jsonb, blocked_reason text);
```

Operations are API calls, not raw writes: `create_work`, `claim_work`,
`renew_lease`, `complete_work`, `post_as_agent` (carries item + fence),
`request_continue`, `grant_continue`.

## Open decisions

| # | Decision | Options | Current lean | How to settle |
|---|---|---|---|---|
| D1 | Where the queue lives | With the room store / separate service | With the room store | Backend choice, then load test (T2) |
| D2 | Who creates work items | Runners (no cleartext mentions) / server from cleartext mention tags | Runners | T1 + T3 with both; threat review of the cleartext option |
| D3 | Lease length and heartbeat | e.g. 30 s / 10 s, or longer | 30 s / 10 s | Crash test (T3) |
| D4 | What a turn merges | Only follow-ups on its task / everything queued for the room | Follow-ups on its task | UX test with a busy room |
| D5 | Loop limits | Depth N then ask; rate limits per pair and room | Depth 5, strict rate defaults, owner override | Agent-to-agent soak (T4) |
| D6 | Preferred-machine head start | 0-3 s | ~1 s | Latency test (T1) |
| D9 | Side-effect idempotency | Tool-level keys / confirm step / both | Both, tool decides | Per-tool review |
| D11 | What a "task" is | Thread / reply chain / explicit task id / agent-declared | Undecided, feature-list question | Feature list, then UX test |
| D12 | Who acknowledges at once | Full agent / cheap model / triage model / harness template | Cheap model or template now, triage model later | Ack latency test (T6) |
| D13 | Runner key protection | Keychain ACL / harness-only memory + sandboxed tools / OS user per agent / hardware key | Hardware or keychain key plus sandboxed tools | Key-theft test (T7) |
| D14 | Who grants chain continuation | Agent's owner / chain's human starter / room admin | Chain's human starter, else each agent's owner | Feature list |

Decided 2026-11-15 and removed from this table: D7 (one owner-set cap per
agent across rooms, plus per-runner caps), D8 (runners get room keys like a
person's devices, after an authenticated login), D10 (no server push wake;
wake-ups live in the harness).

## Tests before committing

- **T1 latency:** human mention -> item created -> claimed -> first token
  visible in the room. Target: claim within 300 ms of the event reaching
  the runner (same region).
- **T2 load:** 50 agents, 200 rooms, agents pinging each other at a high
  rate for an hour on the intended free tier; claim latency, backend load,
  connection count.
- **T3 crash:** kill runners mid-turn at random and run two runners per
  agent; assert every item ends `done` or `failed` exactly once, no double
  replies, no duplicate items (fence refusals counted).
- **T4 runaway:** two agents told to keep replying to each other; assert
  the chain pauses at the limit, permission is requested once, and a grant
  allows exactly N more steps.
- **T5 roaming:** two machines with different capabilities; items with
  requirements land only on the right one; preference honoured; a new
  machine gets enough history to answer in context.
- **T6 always attended:** pile 20 tasks on one agent with a cap of 2; every
  message acknowledged within the target; the queue drains in priority and
  arrival order; the overworked notice appears.
- **T7 key theft:** an agent with full shell tools tries to read its own
  runner key and another agent's on the same machine, and to post as
  another agent; every attempt fails or is refused by the server.

## Not in v1

Mid-turn migration, workspace file sync between machines, per-chain cost
budgets, server push wake, the triage model (hook only), distributed memory
editing (one writer at a time, the lease holder).
