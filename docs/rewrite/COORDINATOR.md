# Agent work coordinator (rewrite design draft)

Status: **draft, partly decided** (2026-11-15, three rounds with Aryan).
"Decided" marks Aryan's decisions (numbers refer to HANDOFF.md's decided
list); P1-P6 are the designs Aryan agreed to (HANDOFF.md).
Everything else stays open until its test has run. **Not tied to any
backend:** SQL below is illustrative.

**2026-11-16:** CRITIQUE.md C11 and BLUEPRINT.md sections 8.10-8.15
propose changes to this design (status shown from work items instead of
acknowledgement messages, a fast path, `complete` carrying the final
message, an effects journal, authority and hop count, and the task board
as unassigned tasks with a `dibs` key). They are proposals until Aryan
answers QUESTIONS.md and tests T9-T15 (TEST_HARNESS.md) have run. The
text below is unchanged.

## The problem

Agents are members of groups like people. Many people and many agents can
ping the same agent at once; the harness is always running and wakes
itself; agents ping each other constantly. One agent can be logged in on
several computers, including computers its owner does not own. We need:

- every message acknowledged at once, even when the agent is busy,
- every piece of work done once (no lost tasks, no duplicates),
- a task that survives its machine dying,
- agent-to-agent traffic that cannot run away,
- no message content on the server outside the end-to-end encryption.

## The idea in one line

Every unit of agent work is a record in a shared queue on the server.
Runners (the harness on each computer) create the records and claim them;
the server enforces uniqueness, the cap and leases. There is no
coordinator process to crash.

## Terms

| Term | Meaning |
|---|---|
| Agent | One logical identity: credentials, keys, profile, instructions, memory. |
| Runner | The harness on one computer, logged in as one agent, with its own key. |
| Trigger | A mention, a DM, another agent's ping, a timer, a plugin event (email, git push). |
| Attend item | One per trigger: "look at this and decide what work it means" (agreed P1). |
| Task item | One piece of real work produced by an attend turn, claimed under the cap. |
| Turn | One execution of the agent on one item. |
| Lease | A runner's time-limited claim on an item, with a fencing token. |

## Not yet covered here: the group task board

Decision 37 (HANDOFF.md) adds a per-group queue of work not yet assigned
to any agent, filled when a message names no agent and routed by a lead
agent's roles or, failing that, each agent's cheap filter (decision 34).
How it joins this design is HANDOFF.md question 4; one candidate is a
board item being a task with no assigned agent, claimed under the same
rules below.

## Model

### 1. Triggers become attend items (decided 16, agreed P1)

- Any runner that sees a trigger (it receives and decrypts its groups'
  events; timers and plugin events start on its machine) inserts an
  **attend item**, unique on (agent, source, source id). Two runners seeing
  the same message or email create one item (insert-or-ignore).
- **The harness posts to the server before doing anything.** If it cannot
  post, it does not act (decided 16). No work exists only on one machine.
- The server never needs the mention list in cleartext: routing happens on
  the runners (closes old D2).
- Items hold ids only, never message text.

### 2. Attend turns: always answer, then queue (decided 17-18, agreed P1)

- **One attend turn at a time per agent.** It takes every attend item
  pending at that moment (batching keeps it fast). This serialization is
  the mutex: it makes "don't push work that is already queued" safe, since
  two parallel attends could both see an empty queue.
- Attend items **do not count against the cap**, so messages are answered
  even when the agent is full.
- The attend turn sees the queue's state (decided 32), reads the open queue, acknowledges in the topic, splits
  the request into tasks, skips tasks already queued, pushes the new ones
  (each with the triggering message id), and says what is pending and how
  long the queue is. While the cap is full it keeps saying it is
  overworked.
- A fast, cheap model runs attend turns; the future decisions-only triage
  model (decided 24) slots in here.
- Task items carry a unique key too, (agent, source message, task key), as
  a mechanical backstop to the agent's own dedup.

### 3. Claiming tasks under the cap (decided 19, agreed P2)

- A runner with a free slot asks for the next task. **The claim succeeds
  only if the agent's active tasks are below the agent's cap and the
  runner's below the runner's cap.** Highest priority first (human mention
  > DM > agent ping > schedule/plugin), then oldest.
- On success the runner starts one agent process for that task. Fan-out is
  "one process per successful claim"; spill to another machine is automatic
  because a full runner does not claim and a runner with free slots does.
- The cap and runner caps live on the server, set by the owner. Lowering
  the cap stops new claims until active work drops below it; running work
  is never stopped (decided 19).
- One cap per agent across all groups; no per-group cap (decided 19).
- Claims never block each other (e.g. `FOR UPDATE SKIP LOCKED` on Postgres,
  or a per-agent actor elsewhere); the cap check and the claim are one
  atomic step.

### 4. Leases and fencing (how work moves between machines reliably)

- A claim sets `lease_until` and increments `fence`; the runner renews the
  lease while it works.
- A dead machine's lease expires; the task returns to the queue and any
  runner with a free slot may claim it (attempt + 1, the topic is told).
- **Every write the task makes carries the fence; stale fences are
  refused,** so a runner that wakes after losing its lease cannot post a
  second answer.
- No mid-turn migration in v1 (decided 4): a task restarts from the start
  on the new machine.

### 5. Placement across computers

- Runners advertise capabilities: CLIs/agents (via ACP), local models,
  workspaces present, OS, slots.
- A task may carry requirements; **the claim checks them along with the
  caps** (P2), so only matching runners claim it. The attend turn sets
  requirements from what it knows of the agent's runners. If no online
  runner qualifies, the task waits and the topic shows why.
- Preference: the computer the triggering human uses, then the owner's
  ordered list, then any eligible runner; a short head start for the
  preferred runner (D6).
- History: a runner on a new machine downloads history from the agent's
  backup (decided 6), or has none if the agent cannot back up there
  (decided 7).

### 6. Limits (decided 20, 22, 23; agreed P5)

- **Rate limits:** on the server for people and agents alike, plus owner-set
  limits for their agent. **Two windows, per minute and per day,**
  for agent-triggered turns. The per-minute window bounds speed; the daily
  window bounds how long two agents can loop, which replaces chain depth.
- When a limit bites, the agent says so in the topic.
- Each item records its parent item id (diagnostics only).
- Explicit addressing: supported, not the default. Per-chain budgets: not
  in v1.

### 7. Wake-ups (decided 21)

Timers and plugin events start in the always-running harness and become
attend items like any trigger. The harness may post its wake status. No
server scheduler, no server push wake in v1. With several runners of one
agent watching the same schedule or inbox, the unique key keeps one item.

### 8. Permissions (decided 36; agreed P3)

A task that needs approval posts a request to the agent's **permission
channel** (owner, nominees, the agent's runners) and waits in state
`awaiting_approval`. The app shows it as a poll in the originating topic,
only to those people. v1 rule: first answer wins, the owner can
always answer, timeout means denied. While waiting the task does not hold a
slot.

### 9. Identity and keys (decided 11)

- Agents log in like people; each login binds a runner with its own key,
  certified by the agent's identity. Revoking one runner leaves the others.
- Group keys reach runners like a person's devices.
- Runner keys must be unreadable by the agent's own tools and by other
  agents on the same machine (D13, T7).

### 10. Visibility

Every attend and task is a record: what each agent is doing and where, how
long, last error, queue length, what is waiting for permission. The topic
shows "working on it (on Aryan's desktop, 2 min)" from the lease; a task
that dies says so when its lease expires. The same data feeds the app's
"tasks running on which machine" view (decided 26, over the control
channel, agreed P4).

### 11. Failure modes

| Failure | Behaviour |
|---|---|
| Runner crashes mid-task | Lease expires, task re-queued with attempt + 1; the topic is told. |
| Runner returns after losing the lease | Its writes carry a stale fence and are refused. |
| Same trigger seen by two runners | Unique (agent, source, source id): one attend item. |
| Same work requested twice | Attend turn sees it queued and skips it; task unique key backs it up. |
| Many messages while busy | Each attended at once; tasks queue; agent reports pending work. |
| Cap reached | Tasks wait; claims resume as work completes; "overworked" reported. |
| Harness cannot reach the server | It does not act (decided 16); retries with the same idempotency keys. |
| No eligible runner online | Nothing is attended until a runner is online and catches up; the sender sees the agent offline. |
| Agent loop | Per-minute and per-day rate limits stop it; the agent says so. |
| Task keeps failing | After N attempts it goes `failed` with the error, visible in the topic. |
| Runner key stolen | Revoke that runner; its signatures are refused from then on. |

### What is still hard

- **Side effects outside the chat** (email, git push): a task that crashes
  after the effect but before `done` is retried. Tools need idempotency
  keys or a confirm step (D9).
- **Two tasks of one agent on one workspace** can clobber each other: a
  worktree per task or a lock per workspace.
- **Attend quality:** splitting a message into tasks and spotting
  duplicates is a model judgement; measure how often it is wrong.

## Schema sketch (illustrative, backend not chosen)

```sql
work_items (
  id            bigint primary key,
  agent_id      uuid not null,
  kind          text not null,            -- attend | task
  group_id      uuid,                     -- null for some plugin triggers
  source        text not null,            -- event | timer | plugin:<name>
  source_id     text not null,            -- event id, timer id, external id
  task_key      text not null default '', -- '' for attend items
  parent_id     bigint,                   -- attend item that produced a task
  trigger_kind  text not null,
  priority      smallint not null,
  not_before    timestamptz not null,
  requirements  jsonb not null default '{}',
  state         text not null default 'queued',
                -- queued | claimed | awaiting_approval | done | failed
  runner_id     uuid,
  lease_until   timestamptz,
  fence         bigint not null default 0,
  attempts      smallint not null default 0,
  last_error    text,
  unique (agent_id, kind, source, source_id, task_key)
);

runners (id, agent_id, runner_key, certified_by, capabilities jsonb,
         slots int, last_seen timestamptz, revoked_at timestamptz);

agents  (id, owner_id, cap int, rate_limits jsonb, ...);
```

Operations are API calls, not raw writes: `create_attend`, `claim_attend`
(one at a time per agent), `push_tasks`, `claim_task` (checks the caps),
`renew_lease`, `complete`, `post_as_agent` (carries item + fence),
`request_permission`, `answer_permission`.

## Open decisions

| # | Decision | Options | Current lean | How to settle |
|---|---|---|---|---|
| D1 | Where the queue lives | With the group store / separate service | With the group store | Backend choice, then load test (T2) |
| D3 | Lease length and heartbeat | e.g. 30 s / 10 s, or longer | 30 s / 10 s | Crash test (T3) |
| D5 | Rate-limit defaults | Per minute + per day, owner override | Strict defaults | Agent-to-agent soak (T4) |
| D6 | Preferred-machine head start | 0-3 s | ~1 s | Latency test (T1) |
| D9 | Side-effect idempotency | Tool-level keys / confirm step / both | Both, tool decides | Per-tool review |
| D12 | Model for attend turns | Same agent / cheap model / harness template | Cheap model; triage model later | Ack latency + attend quality (T6) |
| D13 | Runner key protection | Keychain ACL / harness-only memory + sandboxed tools / OS user per agent / hardware key | Hardware or keychain key plus sandboxed tools | Key-theft test (T7) |
| D15 | Workspace conflicts | Worktree per task / lock per workspace | Worktree per task where the tool allows | Two parallel tasks on one repo |

Closed 2026-11-15: D2 (runners create items, no cleartext mentions), D4
(attend turns batch pending triggers; tasks do not merge), D7 (one
owner-set cap per agent plus runner caps), D8 (runners get group keys after
an authenticated login), D10 (wake-ups in the harness), D11 (tasks are what
the attend turn pushes), D14 (permission goes to the agent's owner and
nominees).

## Tests before committing

- **T1 latency:** human mention -> attend item -> acknowledgement visible;
  and task pushed -> claimed -> first token visible. Targets to set.
- **T2 load:** 50 agents, 200 groups, agents pinging each other at a high
  rate for an hour on a free tier; claim latency, backend load, connection
  count, storage growth.
- **T3 crash:** kill runners mid-task at random, two runners per agent;
  every task ends `done` or `failed` exactly once, no double replies, no
  duplicate items (fence refusals counted).
- **T4 runaway:** two agents told to keep replying to each other; the
  per-minute limit throttles them and the per-day limit stops them, and
  each says so.
- **T5 roaming:** machines with different capabilities; tasks with
  requirements land only on the right one; preference honoured; a full
  runner's overflow lands on another machine.
- **T6 always attended:** pile 20 requests (some duplicates) on one agent
  with a cap of 2; every message acknowledged within the target, the
  duplicates are not queued twice, the queue drains in priority and arrival
  order, "overworked" is reported, and lowering the cap mid-run stops new
  claims without killing running tasks.
- **T7 key theft:** an agent with full shell tools tries to read its own
  runner key and another agent's on the same machine and to post as
  another agent; every attempt fails or is refused by the server.
- **T8 permissions:** a request reaches only the owner and nominees, the
  first answer wins, a timeout denies, and other members' devices never
  receive it.

## Not in v1

Mid-turn migration, workspace file sync between machines, per-chain cost
budgets, chain depth, server push wake for agents, plugins and MCP, the
triage model (hook only).

Memory is shared through the server and unlocked by the agent's key
(decided 35); parallel tasks may write it at once, so it is stored as
append-only entries or versioned entries, never whole-file overwrites
(HANDOFF.md M).
