# intercom — sending a letter: addressing, the body, relays, waited on or deferred, examples

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### How an address resolves (`resolve`, and inside `send`)

1. Exact match (after folding) against every agent's `identity`, `aliases`,
   `names` → **resolved** if exactly one agent matches; **ambiguous** (exit 3)
   if several do.
2. Otherwise **unknown** (exit 2) — with suggestions: agents whose identity /
   alias / name *contains* the input (or is contained in it), or whose
   `description` mentions it. "the intercom agent" → folded `the-intercom-agent`
   → contains the name `intercom` → suggests `ai-dev-plugins`. Where an access
   layer is on this machine, it is asked whose **subject** the words are, and its
   keepers are listed too. They are candidates: nothing is sent, the exit is 2.

### The negative scenario, step by step

The user says "напиши агенту плагинов". `send 'агенту плагинов' <slug>` does not
resolve. What happens next is driven by the script's own refusal text, not by
memory:

1. **One suggestion that is clearly the one** → resend as
   `send 'агенту плагинов' <slug> --to ai-dev-plugins`. The message is delivered
   there, `to_input` keeps the hint, and the hint is recorded as a name of
   `ai-dev-plugins` — next time it resolves directly.
   **The words are a subject, and the access layer names its keeper** ("write to
   whoever has the catering") → `send <keeper> <slug>`, the identity alone: with
   `--to` the subject would become that agent's name.
2. **Several suggestions, or none** → `directory`, then **ask the user** which
   agent they mean. Never guess a recipient. Then resend with `--to` as above.
3. **The hint is circumstantial** ("the one from yesterday") → it is not a
   name; resend with the identity alone (`send ai-dev-plugins <slug>`) and
   nothing is recorded.
4. **The hint already routes to a different agent** and the user insists on
   another → `--to` delivers as told but does **not** move the name; the output
   says how to move it (`names rm --for … && names add --for …`) if the
   directory is wrong.
5. **The recipient has genuinely never registered** → `--first-contact` creates
   inbox `<hint>`. When that repo later registers a name that folds to `<hint>`,
   its session-start check reports an *unclaimed inbox* and offers
   `claim <hint>`, which moves the messages into its canonical inbox (rewriting
   `to:`, keeping `to_input` as the trace) and records the name.

### Sending a message

0. Not sure who the user means? `intercom.sh directory` lists every agent with
   its names, or `intercom.sh resolve '<what the user said>'`.
1. Run `intercom.sh send <target> <slug> [--title …] [--from-agent …]`. The
   script resolves `<target>` to a canonical identity (via the directory),
   creates `<store>/<canonical>/<slug>.md` from the template with the envelope
   + banner filled in, registers the sender, and prints the path.
2. **Edit that file's body**: replace the placeholder comment with the actual
   brief — what to do, why it matters, acceptance criteria, reference paths. Do
   **not** touch `from`/`to`; they are resolved.
3. Report the path to the user. **Do not commit anything** — the store is
   outside all repos.

**Send from the project.** The sender in the envelope is this directory's
identity. Outside a project it falls back to the directory's name, and unless
that directory was registered on purpose no agent answers to it — a reply
could never come back. So `send` refuses there, the same way it refuses a
recipient nobody answers to: run it from the project's checkout, or register the
directory as a project first. Field case (2026-09-29): two letters signed
`from: letters`, sent from a directory of that name outside the checkout.

**The body already exists as a file?** — typically because the project keeps a
copy of every outgoing letter and audits against it. Then send it with
`--body <file>` instead of step 2: the letter's body is that file byte for byte,
the placeholder is gone, and `send` compares the written body against the file
before it reports success. Do not splice a file into the placeholder by hand:
that needs to know where the template's comment begins and ends, and a slip in
it is a divergence between "sent" and "kept" that neither side rereads.

An empty or unreadable file, or one that still holds the template placeholder,
is refused **and nothing is written** — a letter with no body looks sent. The
body is taken as written, with no token substitution. Works with `--reply-to`.
The body is read once, so a stream is a file like any other: `--body /dev/stdin`
with a heredoc or a pipe, or `--body <(…)`; an empty stream is refused the same
way.

**An outgoing text with `channel:` goes from below its line.** A file whose
frontmatter declares `channel:` — the form `/vdm-comms:meetings` gives every
outgoing draft: frontmatter, a service header for the sender, a `---` line, the
text — is sent as the text below that line, byte for byte; the frontmatter and
the notes above the line stay in the kept copy. Such a file with no `---` line
below its header is refused, nothing written: nothing marks where the letter
starts. Any other file is still the body as a whole. Field case (HQ,
2026-10-07): a brief sent from a kept draft arrived with its frontmatter and its
notes-to-self on top, and was fixed by hand before it was read.

**The heading.** A body whose first non-blank line is a `# heading` keeps it as
the letter's heading, and the template's `# <title>` is not written above it —
a kept copy usually starts with one, and measured 2026-09-30, 142 of the 344
letters sent since `--body` appeared carried two headings in a row. When
`--title` differs from the body's heading, `send` says which one the letter
shows. A body without its own heading gets the title from `--title`, as
before.

If `send` refuses with *no agent is registered as "<target>"*, follow the
refusal text (§ The negative scenario, step by step): resend with
`--to <identity>` once the recipient is clear — it delivers **and** records the
user's word as that agent's name; ask the user if it is not clear; use the
identity alone for a hint that is not a name. Only when the recipient genuinely
has never registered (a brand-new repo) use `--first-contact`.

**One slug names one letter in an inbox — archive included.** A reference
`<identity>/<slug>` is resolved in the inbox and its `_done/`, so `send` refuses
a slug the recipient already holds in either. The refusal names the archived
letter, offers a free slug, and gives `--reply-to <identity>/<slug>` in case the
new letter continues the old one. Field case (echelon, 2026-10-06): a sender
reused a slug a day later, and the reply to the new letter was refused as
ambiguous with nothing to qualify it by. A clash already on disk — left by an
older version — `reply` handles itself: it archives the brief first, where the
clash gives it a name of its own (`<slug>.<time>`), and links the outcome to
that name.

### The relay form — reference the previous letter, never paste it

A relay is a letter that travels: A writes to B, B adds facts and passes it to
C, C to D. Each hop adds something; none of them should re-transmit what came
before.

**Measured on the whole store, 2026-09-22: one relay in 318 letters** — and it
arrived as 64 KB with two levels of `>` quoting, 288 of its 550 lines being
text the last recipient had already been able to read. Nothing forced that.
The store is **one machine-level directory and every inbox is a sibling**, so
the previous letter was openable by path the entire time. What was missing was
a form for naming it.

```bash
intercom.sh send <to> <slug> --title '…' --reply-to <ref>
```

`<ref>` is `<identity>/<slug>`, or a bare `<slug>` when only one letter carries
it. Both the inbox and its `_done/` archive are searched, so a letter that has
already been picked up still resolves.

What it does, and deliberately no more:

- writes **`reply-to: <identity>/<slug>`** into the envelope — an address, not
  a copy;
- renders a `↩ **CONTINUES:**` line in the banner naming the previous letter
  and its title;
- makes `check` print what an incoming letter continues, and `chain <slug>`
  walk the whole way back.

**The chain is derived, never stored.** Each letter names only its immediate
predecessor; `chain` follows the links. So there is no list to keep in sync,
and a link that moves (inbox → `_done/`) cannot make a stored path lie. A
missing link and a cycle are both **reported by name** rather than ending the
walk quietly — a chain that stops early looks exactly like a chain that was
complete.

**An unresolvable `--reply-to` is a hard stop and nothing is written.** Same
law as an unresolvable recipient: a letter naming a letter that does not exist
is worse than no letter, because the reader cannot tell a broken link from an
unbroken one. Ambiguity refuses too, and names every candidate.

When you are the one continuing a relay: write **only what you are adding**,
and reference the rest. The recipient can open every link.

### A letter nobody waits on is deferred

The owner (2026-11-28), seeing an intercom session started for one incoming letter
that blocked nobody's work: *"it doesn't block anyone's work — it isn't frugal. When it
is orchestration — fine. Here it is pure deferral."* Measured the same day on both
machines: 714 intercom sessions in twelve days. Of them, 46 to 120 handled nothing but
outcomes nobody waited on, and of ten briefs read by hand, two were waited on. Each start
is a whole agent session: hooks, rules and skills loaded, and a slot of vdx's machine
limit.

- **Orchestration wakes, deferral does not.** A letter is waited on when its sender's
  work stops until it is answered: a brief whose outcome the sender needs to go on, an
  answer a session is waiting for, a question in a chain of agents. Everything else is
  deferred: an item for the owner's list at an HQ, a note, an FYI, an outcome whose ball
  is on nobody right now.
- **A failure in what the recipient watches wakes, though the sender does not stop.** A
  backup that did not run, a build or a deploy that broke, reported to the HQ that
  watches it: the hard deadline is the HQ's, and the sender is the only one who knows.
  `--waits '<what broke; what is lost until it is fixed>'`. The line runs through the
  outcome, not the subject: the report that the night went well stays deferred, and so
  does a failure already repaired. An HQ's decision of 2026-12-19: its hands wrote of a
  night's results by an ordinary letter, no HQ session was open, and a failure on a
  Friday night would have been read on Monday.
- **The sender says it, with `--waits '<what of yours waits on it>'`** on `send` or
  `reply`. It writes `waits:` into the envelope, and the letter goes as before: woken,
  started, or told why not. A letter without it, brief or outcome, wakes nobody and
  starts no intercom session. `send` prints `⏸ deferred` and the price for this letter,
  not in general — the owner (2026-11-30): what matters is that the agent knows the flag
  *and the price of leaving it out*. Its intercom session live here: it takes the letter
  at its next wake or check. One active on the other machine: there, while it is open.
  None: where and when the recipient was last active, and that the letter lies until its
  next session — one started for a letter that is waited on, or one the user opens. Then
  the one command that changes this: `intercom waits <identity>/<slug> "<what waits on
  it>"`. Agents decide by that output: of 84 sends since 11-29, 6 carried `--waits` at
  once and 14 were marked waited on after the line.
- **The user is to open the session that does it? The task stays in the letter.** Send it
  with `--topic '<a few words>'` and hand the user the line `send` prints, which carries
  that topic and nothing else; the session it opens finds the letter by the topic. The
  line is no advice to open a session for every letter: with no such step, leave it out.
  Field case (2026-12-24): the line's topic was the whole task, and the owner had expected
  it in the letter.
- **Read the `⏸ deferred` line and decide.** The owner: the agent that sent the letter
  has to understand it is deferred, and decide whether that suits it. If your next step
  waits on the answer, run the `waits` line in the same turn. Otherwise leave it.
- **Tell the user in one line what the `⏸` line said**, when they hear of the letter at
  all: «the letter lies with X; its intercom session on <machine> takes it at its next
  wake» or «X has no session now; its next one takes it — nothing for you to do». Not
  "tell me whether to wake it": whether a session is woken is the mechanism's call, not
  the user's and not the sender's. Field case (2026-11-30): a sender asked the owner
  exactly that, and the owner answered that waking is the access layer's job, not the
  sender's and not his.
- **The same line for a letter one session is for:** which session has it, and that it was
  woken or waits — «handed to the session on the menu; it takes it at your next message
  there or here». The owner (2026-11-04) of a session that handed work on in silence:
  «явно мне пиши что ты передал».
- **Waited on by construction, no flag needed:** the answer to a session that asked
  (`for-session`, § An answer goes to the session that asked), a letter sent to one
  session by its id (`--for-session`, the same section), a question for the user
  (`ask`) and its answer, and a letter on a focused session's topic. A note to your own
  project — not a letter to another session of it — keeps its own rules (§ Intercom sessions → "A note to its own project").
- **A deferral does not rot.** `sent` names a deferred letter as deferred while it is
  under 3 days old and wakes nobody. Past that it offers the wake or the start as before,
  and the session-start line already names letters of yours unpicked for 3+ days.

## Examples

### Send a brief by the name the user used

```
# user: "напиши агенту vdm, что …"  /  "tell the intercom agent that …"
/vdm:intercom resolve vdm                    # → ai-dev-plugins
/vdm:intercom send vdm gates-axis-verdict --title 'Gates: strength vs reach'
# → staged <store>/ai-dev-plugins/gates-axis-verdict.md  (to: ai-dev-plugins, resolved from "vdm")
```

### Register this repo's names (what the session-start check asks for)

```
/vdm:intercom register --name 'vdm' --name 'vdm plugins' --name 'intercom' \
    --describe 'Claude Code plugin suite: vdm (docs-sync, crystal-*, intercom) + vdm-git (guard)'
/vdm:intercom whoami
```

### The user's name for an agent is not in the directory yet

```
/vdm:intercom send 'агенту плагинов' gates-note --title 'Gates note'
# ✗ no agent is registered as "агенту плагинов" — not sending.
#   Did you mean one of these?   • ai-dev-plugins   aka: vdm, intercom, …
#   Next step: … intercom send 'агенту плагинов' gates-note --to <identity>
/vdm:intercom send 'агенту плагинов' gates-note --to ai-dev-plugins
# ✉️  staged … to: ai-dev-plugins (resolved from "агенту плагинов")
#     📇 recorded "агенту плагинов" as a name of `ai-dev-plugins` — next time it resolves directly.
```

### Send a cross-repo brief

```
/vdm:intercom send www.example.org media-metadata --title 'Render 4 media fields' --from-agent 'content agent'
# → staged <store>/www.example.org/media-metadata.md ; then edit the body, report the path.
```

### Note to a future clean session of your own repo

```
/vdm:intercom send <this-repo-identity> resume-here --title 'Where I left off'
# self-addressed; the next session in this repo sees it in the session-start line and via check.
```

Leaving for a clean session? `/vdm:wrap` decides whether the note is needed at
all, and what goes into the crystal instead. The note is one of its three
carriers, and it points to the crystal rather than retelling it.

### Consume your inbox

```
/vdm:intercom check
/vdm:intercom reply media-metadata --done 'Tags written for 214 photos' \
  --link https://example.org/mr/42 --ball 'sender — review the tag list ⏰ 2026-10-03'
                                              # close a brief with its outcome
/vdm:intercom pickup release-note             # archive a letter that asks for nothing
/vdm:intercom pickup big-refactor --grow      # promote into a workitem
```

### Who is out there?

```
/vdm:intercom directory
# 📇 intercom directory — 18 agent(s)
#   • ai-dev-plugins   aka: vdm, intercom, cc-vdm-plugins, vodmal/ai-dev-plugins   — Claude Code plugin suite …   [📬 2 pending]
#   • home-server   — (no description)   ⚠ unnamed
```
