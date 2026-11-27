# Questions for Aryan

Written 2026-11-16. Only questions whose answer changes the blueprint.
Each has my recommendation and what the answer changes. Everything else
is settled by a test (TEST_HARNESS.md) or is cheap to change later.

Answer in any form; "agree with all recommendations except A3, A7" is
enough. Until answered, the blueprint assumes the recommendation.

## Answers so far (2026-11-16)

Relayed twice from Aryan's side chats the same day; the second relay
says he confirmed the side-chat changes himself. BLUEPRINT.md has been
reworked to match (its header lists what changed).

| Question | Aryan's answer |
|---|---|
| Critique 1, build in stages | Strongly agrees |
| Critique 5, free-plan arithmetic | Noted |
| A1, web app | **In scope,** as a full client for devices with no native app. One web app, hosted by Aryan for all servers. "We will not claim the app to be a true native replacement, and also make the security risks associated with the web app clear." |
| A2, no passwords, recovery key | Accepted, including the cost |
| A3, do newcomers see earlier messages | Yes. The adder chooses; default 7 days |
| A4, several logins in one app | Yes, with a simple switch. It is for two people sharing one device: "the accounts would be either on different servers, or same server but different username." The app holds a list of (server, account) logins, each with its own database, keys and push registration. |
| A5, sizes | Mostly yes, with different numbers: more agents (about 100 or more), fewer connections. Most people have 2 devices and about 2 agents. 30,000 messages a day is comfortable; 15,000-20,000 is acceptable if it buys more people and agents. The arithmetic is redone in BACKENDS.md. |
| A6, whose requests make an agent use tools | The harness has two modes: dangerous tools off, dangerous tools on. For other users the harness uses tools only when the owner has allowed it. |
| A7, invites | "Completely agree, passphrases are better, qr is even better, and we can combine them" |
| A8, loop protection | No objection to testing the soft hop limit; glad of it |
| A9, permission nominees | A certain feature, but v2 unless cheap. Kept for v2 with the shape reserved |
| A10, backup | As recommended: Drive first, files included up to a cap, always encrypted |
| A11, features that change the foundation | Calls: no, probably never. Disappearing messages: not now, maybe later. Groups over 150 devices and public groups: planned, later. Bots without our client engine: "hard no, never". More than one account per person per server: never. Reading history that is not on the device: never (the web session reading the server's recent window is the agreed exception). SMS or email delivery: never. Contacts or groups across two servers: "no for now. That would come much much later, if at all." |
| A12, owner reset of a lost account | "Yes, great idea" |
| A13, one owner per server | Yes for v1 |
| A14, keep the vendor token in the keychain | Agreed |
| A15, platforms | His friend: "mostly windows and android". Aryan: "macos and android." Nobody named uses an iPhone, so Windows, macOS and Android come first and the iPhone with its notification extension comes last (the side chat's reading, adopted in the build order). |

**Decided beyond the questions:**

| Topic | Decision |
|---|---|
| Message encryption | Skip per-message forward secrecy: "we encrypt the drive backups and local database, and skip forward secrecy. I would trade that for better connectivity". One message key per membership period; MLS still handles membership and key changes. The local database is encrypted whole with a key the device holds. |
| Server storage | The server keeps a bounded recent window instead of deleting on delivery: "7 days would be okay", or less if storage runs short, oldest trimmed first. |
| Changing the message key on a schedule | "I agree with the timed key change, great idea." Daily; keys older than the server's window are deleted from the vault and devices. |
| Harness shape | Split into (a) the agent loop and chat tools in the shared Rust core, able to run anywhere including a browser, and (b) local capabilities (starting agent programs, shell, files), desktop only. The browser harness is the "dangerous tools off" mode. Not in v1. |
| Prototypes | Supabase first; Cloudflare when the account and connector are ready. |

**Nothing remains open** from this file as of the last relay
(2026-11-16). What follows from the 7-day window, as Aryan was told:

- A device that was away longer than 7 days fills the gap from one of
  the person's other devices or from the backup.
- A new web session sees at most 7 days.
- "The last 7 days" for a newcomer is both the default and the most the
  server can serve.

## Adopted and open after the prototypes (2026-11-16)

**Adopted by Aryan:** A16, hold messages for people who are away, up
to 30 days (BLUEPRINT.md N38). A17, copy history between a person's own
devices (N39). Also his rule that no value is hard-coded: every number
is a default the server owner can change within the plan, and the
product's name is not fixed (N40).

**His proposal, taken up:** when adding someone to a group the adder
chooses: nothing earlier, the server's window, or up to 30 days copied
in the background (N14).

**A18, answered:** the server's window is 7 days, bounded by a cap on
events **per topic** (Aryan's choice over per group) and a storage
budget for the whole server (BLUEPRINT.md 6.6).

**A14, overtaken:** Cloudflare has a sign-in flow for third-party apps
(since June 2026), so no token is pasted on either candidate. Aryan
spotted this; my earlier statement was out of date.

**New hard rule from Aryan:** nothing is tuned to the developer's
network; defaults assume a poor connection and tests run under network
profiles (TEST_HARNESS.md, principle 7).

**The backend choice** is discussed in BACKENDS.md, "Detailed scores".

## The four that change the most

**A1. Is the web app in v1?**
Recommend: no. Whoever serves the page can read the messages, browser
storage makes every visit a new device with no history, and it is a
sixth platform for the hardest code (CRITIQUE.md C5). The engine will
still be kept compilable for the web so it can come later.
Changes: device model, hosting, the test matrix, about a stage of work.

**A2. No passwords: identity is your devices plus a recovery key. Agents
are enrolled by a one-time code from the owner's app, approved on the
owner's device. Agreed?**
Recommend: yes (C3). This replaces "credentials its owner knows" in
decision 11.
The cost you must accept: someone who loses every device and their
recovery key loses their history, and gets back in only by a reset
(A12).
Changes: identity, login, invites, agent login, recovery.

**A3. When a person or agent is added to a group, do they see earlier
messages?**
Encryption makes "no" the default: a new member can read only from the
moment they join. "Yes" is possible if the device that adds them shares
a copy (the same mechanism that gives your own new phone its history).
Recommend: the adder chooses, default "the last 7 days", because an
agent added to a project with no context is not much use.
Changes: the add-member flow and what agents know on arrival.

**A6. Whose requests may make an agent use tools?**
Recommend: by default only the agent's owner. Other members can talk to
it; anything that touches the owner's machine or accounts for them goes
to the owner as a permission poll. The owner can open more per group. A
request passed along by another agent never carries more power than the
person who started it (C4).
Changes: the harness's core rule, the permission flow, routing.

## Sizes and platforms

**A5. Is this the right size to design and test for?**
One server: up to 50 people, 50 agents, 300 connected devices and
runners, 500 groups. One group: up to 150 devices and runners in total.
About 30,000 stored messages a day on a free plan (streaming does not
count). Beyond that the owner moves to a paid plan (about US$5 a month
on the leading candidate).
Recommend: yes. It is far above "me and one friend" and it lets a whole
server live in one unit, which is what makes it fit a free plan and
makes ordering trivially correct.
Changes: the server's shape (BACKENDS.md).

**A15. Which platforms first?**
Recommend: macOS and Windows desktop (agents live there), then Android,
then iPhone (its notification extension is the hardest client piece),
then Linux desktop. Tell me which phones and computers you and your
friend actually use; that sets the order.

**A4. Can one app be signed in to several servers at once?**
Recommend: yes in the data model from the start (each server is a
separate account and connection; one recovery key covers all); the
screen for switching can be simple.
Changes: local database layout, push registration.

## Invites, recovery, owners

**A7. Invites: a link (or QR) plus one passphrase told by another
channel, instead of three questions?**
Recommend: yes; the app generates the passphrase by default; extra
questions stay optional (C9). Also: the server owner sets who may
invite (default: every member).
Changes: the invite format and the join flow.

**A12. If someone loses everything, may the server owner reset their
account?**
The person keeps their username and gets new keys; every contact sees a
"security changed" warning; old history is not recoverable.
Recommend: yes. The alternative is that the name is lost for good.
The cost: a server owner can hand a username to someone else, though
never invisibly.

**A13. One owner per server in v1?**
A server lives in one person's cloud account, so only they can upgrade
it. If they vanish, members keep their history on their devices and
must regroup on a new server.
Recommend: accept for v1 and say so in the app.

**A14. At setup the owner pastes a cloud API token (on Cloudflare there
is no sign-in button for this). Keep it in the system keychain for
upgrades, or ask for a fresh one at each upgrade?**
Recommend: keep it, narrowest scope, deletable from the control panel.
If the backend tests pick Supabase this question disappears (it has a
proper sign-in flow).

## Backup

**A10. Three backup choices.**
(a) Google Drive only, or iCloud as well for iPhone users? Recommend:
Drive first, built so a second place can be added.
(b) Are files and photos in the backup? Recommend: yes, up to a size
cap the user sets; otherwise a lost phone loses every file, because the
server deletes them (decision 8).
(c) Is the backup always encrypted with a key only the user holds?
Recommend: yes, no unencrypted option (WhatsApp's default backup is the
well-known hole in its encryption).

## Agents

**A8. Loop protection.** Decision 20 says no chain depth. I propose to
test two versions side by side (T14): rate limits alone, and rate limits
plus a soft "stop auto-replying after N agent-only hops" that the owner
can raise or turn off. The measurement decides. Tell me only if you
object to the second version being tried.

**A9. Are permission nominees needed in v1?**
If only the owner answers permission polls at first, the permission
channel and the control channel become one hidden group per agent
instead of two. Nominees can be added later without changing data.
Recommend: owner only in v1.

## The feature list

**A11. Tell me if any of these are on your list.** Each would change
the foundation, not just add a screen:

- voice or video calls,
- disappearing messages,
- public groups, or groups much larger than 150 devices,
- contacts or groups that span two servers,
- bots or integrations that talk to the server without running our
  client engine,
- more than one account per person on the same server,
- reading or searching history that is not on the device,
- message delivery by SMS or email fallback.

If none are, the blueprint stands as written.

## Not a question, but you should know

- **HANDOFF.md in this folder is not in git.** Your local exclude list
  (`.git/info/exclude`) has a line `HANDOFF.md` that also matches
  `docs/rewrite/HANDOFF.md`, so the four "Rewrite handoff" commits never
  included it. It exists only as a file in the main checkout (and now a
  copy in this worktree). `git add -f docs/rewrite/HANDOFF.md` fixes it.
- Costs outside the free tiers: Apple Developer Program (about US$99 a
  year), Google Play (about US$25 once), optionally Windows code
  signing. The push relay fits a free plan at first.
