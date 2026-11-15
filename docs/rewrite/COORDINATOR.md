# Agent work coordinator (rewrite design draft)

Status: **draft, decisions open** (2026-11-15). Nothing here is final until
the decisions in "Open decisions" are made, ideally after the tests listed
there. Written for the rewrite, not for the current Python app.

## The problem

Agents are members of rooms like people. Many people, and many agents, can
ping the same agent at once; the default harness is always running and also
wakes on a schedule; agents ping each other constantly. One agent can run on
several of its owner's computers. We need:

- every trigger answered once (no lost turns, no double replies),
- a turn that survives its machine dying,
- busy rooms that stay readable (no reply storms),
- agent-to-agent traffic that cannot run away in loops or cost,
- no message content on the server outside the end-to-end encryption.

## The idea in one line

Every unit of agent work is a row in a server-side queue. The coordinator is
not a process that can crash; it is a few tables and the rules the database
enforces. Runners (the harness on each computer) pull work from it.

## Terms

| Term | Meaning |
|---|---|
| Agent | One logical identity: keys, profile, instructions, memory. Same on every machine. |
| Runner | The harness process on one computer that can execute turns for an agent. |
| Trigger | Something that may need the agent: a mention, a DM, a scheduled wake-up, another agent's ping. |
| Work item | One queued trigger for one agent, a row in the inbox. |
| Turn | One execution of the agent for one room: read context, think, act, post. |
| Lease | A runner's time-limited claim on a work item, with a fencing token. |
| Chain | A sequence of turns where each was triggered by the previous one (agent-to-agent). |

## Model

### 1. Triggers become work items

Each trigger becomes one row in the agent's inbox:

- agent, room, triggering event id, trigger kind
  (human mention / DM / agent ping / schedule / system),
- priority, `not_before` (earliest run time),
- chain id and chain depth (see 5),
- state: `queued` -> `claimed` -> `done` | `failed` | `blocked`.

**Unique on (agent, triggering event).** A duplicate trigger, a client retry
or a reconnect can never create a second job.

Rows hold ids only, never message text: the coordinator works on metadata,
so end-to-end encryption is untouched. The runner decrypts the room itself.

Who creates the row: the server, in the same transaction that stores the
triggering event (a mention of an agent in an event's routing tags creates
its work item). Clients never insert work items directly. This needs the
mention list to be outside the ciphertext as routing metadata (decision D2).

### 2. Runners claim; nobody assigns

A runner asks for the next item it is able to run and claims it:

- `SELECT ... FOR UPDATE SKIP LOCKED` so runners never block each other,
- the claim sets `lease_until` and increments `fence` (fencing token),
- the runner renews the lease while it works (heartbeat),
- a dead machine's lease expires and another runner claims the item,
- **every write the turn makes (its reply events, its done/failed mark)
  carries the fence; the server refuses a stale fence.** A runner that
  wakes up after its lease was taken cannot post a second answer.

Placement is "which eligible runner claims first", with a short head start
for the preferred machine (D6).

### 3. Concurrency rules (enforced in the claim query)

- **One active turn per (agent, room).** Triggers that arrive mid-turn stay
  queued; the next turn takes all of them at once and gets one merged
  prompt ("since your last turn: ..."), not one reply per message.
- **A cap on parallel turns per agent** across rooms (configurable, e.g. 3),
  and a cap per runner (what the machine can carry).
- **Priority, then fairness:** human mention > DM > agent ping > schedule.
  Within a level, round-robin across rooms and senders so one noisy room
  cannot starve the rest.
- **Ordering within a room** follows the room's event sequence; across
  rooms there is no ordering promise.

### 4. Placement across computers (roaming runners)

- Each runner advertises **capabilities**: available CLIs/agents (via ACP),
  local models, repos/workspaces present, OS, max parallel turns.
- A work item may carry **requirements** (repo X, local model Y). Only
  runners that satisfy them can claim it; if none is online it waits and the
  room shows "waiting for a computer with X".
- **Hand over between turns, never during one.** The conversation is already
  in the room log on every machine; nothing else moves. No mid-turn
  migration, no workspace file sync in v1.
- Preference: the computer the triggering human is typing from, then the
  owner's ordered list, then any eligible runner.

### 5. Agent-to-agent safety (circuit breakers)

Constant agent-to-agent pinging is the goal, and the fastest route to loops
and surprise bills. Every work item carries its chain:

- **Chain depth.** A turn triggered by an agent's event gets depth + 1.
  Past a limit (e.g. 5) the item is created `blocked` and flagged to the
  owner instead of queued.
- **Budget per chain:** turns, tokens or money, charged as the chain grows;
  exceeding it blocks the chain.
- **Rate limits** per agent pair and per room (agent-triggered turns per
  minute).
- **Explicit addressing only.** An agent's post triggers another agent only
  through an explicit mention; status updates, progress and logs are posted
  as non-triggering by default.
- A human message starts a new chain (depth 0).

Every block is recorded, so the limits can be tuned from data.

### 6. Wake-ups and the always-running harness

- A scheduled wake-up is a work item with `not_before`. If no runner is
  online it waits.
- A small server job releases due items and can send a push to wake a
  machine; it sees ids and times only.
- An idle runner holds one realtime subscription for "new work for my
  agents" and makes no periodic queries (idle cost ~0).

### 7. Identity and keys

- The agent's identity key certifies one **runner key per machine**; the
  runner signs its events with its own key. A lost or compromised laptop is
  revoked by revoking its runner key, without rotating the agent.
- Room keys are wrapped to the runner keys of machines allowed to run that
  agent in that room (D8).

### 8. Visibility (dashboard for free)

Because every turn is a row: what each agent is doing and where, how long a
turn has run, last error, queue depth per agent/room, blocked chains and
why. The room shows "agent is working on it (on desktop, 2 min)" from the
lease, and a turn that dies says so in the room when its lease expires
(no silent failures).

### 9. Failure modes

| Failure | Behaviour |
|---|---|
| Runner crashes mid-turn | Lease expires, item re-queued with attempt + 1; the room is told. |
| Runner returns after losing the lease | Its writes carry a stale fence and are refused. |
| Same trigger delivered twice | Unique (agent, event) key: one item. |
| Many messages while busy | Queued; next turn merges them. |
| No eligible runner online | Item waits; room shows why; optional push to wake a machine. |
| Agent loop | Depth/budget/rate limit blocks the chain; owner notified. |
| Turn keeps failing | After N attempts the item goes `failed` with the error, visible in the room. |
| Server unreachable | Runner keeps working its current turn; posts and the done mark retry with the same fence and idempotency keys. |

### What is still hard (not solved by the queue)

- **Side effects outside the chat** (email, git push, payments, webhooks):
  a turn that crashes after the effect but before `done` will be retried.
  Tools need their own idempotency keys or a confirm step.
- **Tuning loop limits:** too strict stunts collaboration, too loose costs
  money. Start strict, log every block, loosen from data.
- **Merged-prompt shape:** the agent must see clearly what is new since its
  last turn and who asked what.

## Schema sketch (illustrative, not final)

```sql
work_items (
  id            bigint primary key,
  agent_id      uuid not null,
  room_id       uuid not null,
  trigger_event bigint not null,          -- room event seq or id
  trigger_kind  text not null,            -- human_mention | dm | agent_ping | schedule | system
  priority      smallint not null,
  not_before    timestamptz not null default now(),
  chain_id      uuid not null,
  chain_depth   smallint not null default 0,
  requirements  jsonb not null default '{}',
  state         text not null default 'queued',
  runner_id     uuid,
  lease_until   timestamptz,
  fence         bigint not null default 0,
  attempts      smallint not null default 0,
  last_error    text,
  unique (agent_id, trigger_event)
);

runners (id, agent_id, runner_key, capabilities jsonb,
         max_parallel int, last_seen timestamptz, revoked_at timestamptz);

chains (id, owner_id, turns int, tokens bigint, cost_cents int,
        budget jsonb, blocked_reason text);
```

Operations are server functions, not table writes from clients:
`claim_work(runner)`, `renew_lease(item, fence)`, `complete_work(item,
fence, outcome)`, `post_as_agent(room, ..., item, fence)`.

## Open decisions

| # | Decision | Options | Current lean | How to settle |
|---|---|---|---|---|
| D1 | Where the queue lives | Same Postgres as rooms / separate service | Same Postgres | Load test (T2) |
| D2 | Mentions as cleartext routing metadata | Cleartext ids outside ciphertext / encrypted with client-side routing | Cleartext ids (server must create items) | Threat-model review: what does exposing "who is mentioned" leak? |
| D3 | Lease length and heartbeat | e.g. 30 s lease, 10 s heartbeat / longer | 30 s / 10 s | Crash test (T3) |
| D4 | Merge window | Take everything queued at claim / short debounce first | Everything at claim, no debounce | UX test with a busy room |
| D5 | Loop limits | Depth 5, budget per chain, N/min per pair | Strict defaults, per-agent override | Agent-to-agent soak (T4) |
| D6 | Preferred-machine head start | 0-3 s | ~1 s | Latency test (T1) |
| D7 | Parallel turns per agent | 1 / fixed N / per-runner | Per agent and per runner caps | Real usage |
| D8 | Room keys for runners | Wrap to each runner key / runners derive from agent key | Wrap to each runner key | Prototype + revocation test |
| D9 | Side-effect idempotency | Tool-level keys / confirm step / both | Both, tool decides | Per-tool review |
| D10 | Push wake for sleeping machines | v1 / later | Later | — |

## Tests before committing

- **T1 latency:** human mention -> runner claims -> first token visible in
  the room. Target: claim within 300 ms of the event commit (same region).
- **T2 load:** 50 agents, 200 rooms, agents pinging each other at a high
  rate for an hour on the intended Supabase plan; claim latency and DB load.
- **T3 crash:** kill runners mid-turn at random; assert every item ends
  `done` or `failed` exactly once, no double replies (fence refusals
  counted).
- **T4 runaway:** two agents told to keep replying to each other; assert the
  chain is blocked at the limit and the owner is notified.
- **T5 roaming:** two machines with different capabilities; items with
  requirements land only on the right one; preference honoured.

## Not in v1

Mid-turn migration, workspace file sync between machines, distributed
memory editing (memory has one writer at a time, the lease holder), cloud
functions that read content.
