---
name: letters
description: "The communications skill: what an outgoing text — a letter, a chat message, an SMS, a ticket comment — carries and what stays out of it: goal, one subject, the addressee, register, claims with a source, the sender's commitments, who may write to a person (`trust` in the HQ's people/), the cutting pass, replying in a thread, incoming mail, other agents as addressees, the check before it is shown (what a claim rests on, a second reader). Use before and while drafting any text a person outside this session will read: a letter, a chat message, a ticket comment (including the comment of a link or a transition), a brief to another agent — and when reviewing one before it goes. The file mechanics (draft marker, sent:, form per channel, attachments) are /vdm-comms:meetings. Triggers include: «письмо», «написать», «ответить», «черновик», «сообщение в чат», «комментарий в тикет», «комментарий к связи», «бриф агенту», draft a letter, write to, reply, message, ticket comment, link comment."
license: MIT
---

# Communications — what an outgoing text carries

## Purpose

A text to a person — a letter, a chat message, an SMS, a ticket comment — is
written in minutes and read by someone who was not in the session. The skill's
id stays `letters`, for the links projects already hold; "letter" below is any
of these texts unless a section names its channel. The pitch of a meeting
(`pitch.md`) is one of them too — outgoing text, only spoken: every line of it
goes by this skill, the cutting pass (§ 9) included (`/vdm-comms:meetings` →
*Who reads which file*). Everything the session knew
and the reader does not — the plan, the history, the correction that happened on
the way — is noise to them, and some of it is harm. This skill is the discipline of the text itself: what goes in, what
stays out, in what order it is checked.

The **file** a letter lives in — `draft: true` until a person sends it, `sent:`
afterwards, the form a channel requires, the 📎 checklist, raw `.eml` — is the
contract of `/vdm-comms:meetings` and its linter. This skill does not repeat it.

Start a draft from the scaffold (`/vdm-comms:meetings` → *Start a draft from the
scaffold*), not from a neighbouring letter — and not in the chat. A draft
written straight into the conversation brings no checklist and meets no hook:
the steps that come before the text (§ 5, who may write to this person; the
`trust` in the HQ's profile) are skipped exactly there. Field case (a hand,
2026-10-19): a letter to someone outside its tickets was drafted in the chat, the
hand set that person's `trust` in the HQ's card itself and offered to send it —
everything past the HQ, with the rule loaded.

**Every round goes into the file.** A draft worked over in the chat for several
turns is rewritten in its file at each round, not only the decisions about it:
the next session, the letter's versions and the guards read the file, not the
chat.

**The short form arrives by itself.** Creating a draft — with the scaffold, or
with a write of a new `*/comms/*-out.md` — brings a checklist into the
context, with the letter's register and the project's language when they are
declared. It is this skill compressed to checks; go through it before the draft
is shown to anyone, and open the sections below when a line does not settle.

## 1. Before the text: goal and one subject

- **Name the goal before writing a word**: what changes, or what you learn, once
  the letter is answered — one or two points, taken from the owner's words, not
  one of yours put in their place. It goes into `goal:` in the frontmatter. If it does not fit in one sentence, the letter is not ready.
- **If the most likely answer is "yes, sure" or "we'll see", do not send it.**
  Ask about the mechanism, not for permission to do the obvious.
- **What you can assume is not asked.** Before each question in the text: can I
  name the assumption it would settle? Then it becomes a plan — a preliminary
  split, the day, who brings what — and one line for whoever wants another
  variant: an answer is owed only on disagreement. Field case (an HQ,
  2026-10-13): a letter to a trip's drivers ended with "how many can you take?";
  the owner: again, no extra questions — start from an assumption, call it a
  preliminary distribution, and ask only whether they want a different one.
- **A question whose answer the asker already sees gets no draft.** Before
  answering, look where they look themselves: their ticket, a bot's comment on it,
  the state of the merge request. If the answer is there, nothing is drafted, and
  the item in the track says "not answering" with the reason. Test: what would
  they learn from our message that the artifacts they read do not show? In doubt,
  one line to the owner — "I do not propose answering, because …" — not a ready
  text with a fork. Field case (2026-10-09): a colleague asked the owner in a work
  chat whether the release went out and whether their commit was in it; a reply
  was drafted, while the deploy bot had already said both in the colleague's own
  ticket. The owner: no answer, it is clear as it is.
- **Ask only for what the reader can do on reading.** Before each request, lay
  out what has to happen for them to be able to do it. Where a step of ours
  stands in that chain and is not done, the request turns into a report of our
  step and names what we will ask for once it is done. Test: could they do it
  right after reading, with nothing from us first? Field case (an HQ,
  2026-10-27): a draft to an outside partner asked for a key to a test host and
  for our extension to be switched on; the switch needed a developer account of
  ours and the extension sent to moderation, and neither had happened. The
  owner: too early — we ask them for what they cannot do because we have not
  done ours; a slightly different text is more honest.
- **A double goal** (for now and for later) needs a sentence in the text for each
  half. A half with no sentence is either written or dropped.
- **One subject per letter**: one request or one statement, fixed before the
  first sentence. Every sentence carries it or goes.
- **One addressee, one letter.** Before starting a draft, look for an unsent one
  to the same person — a family is one addressee. Two that would go at the same
  moment on the same condition become one letter: the answer to theirs first,
  then what we meant to say anyway. A different send date or condition — one has
  a deadline, the other waits for a gate — is one question to the owner with a
  recommendation, never a silent merge.
- **Ask for the whole reach of the change.** A manual workaround is asked for
  every environment the same change will reach, not only the one where it broke.
  Test: where else will this be needed once the change lands? A request to
  change a list of values names the whole set it should end up with — every
  variant seen — not a pair "X in use, Y in the list": a pair reads as a swap,
  and what already matched is lost.
- **What is already in flight on this subject**, before the first word: letters
  sent where one part was asked and another done, open items in the track, other
  people's requests to the same person — and theirs to us: a request of ours is
  not laid over one of theirs that still waits for an answer. Answering an event
  of a channel, search the `comms/` of every track first: another session may
  have drafted an answer to the same event already. A finding such as "it does
  not work on prod" is first the unfinished half of an open request, and only
  then a fact for a third person.
- **Writing into someone else's artifact — a ticket, an epic, a document, a
  thread — read it live before the draft, and build the draft from it.** Our
  notes are a source of facts, not the frame. The artifact gives the place
  (where its author called you, § 2), the words (its terms, not our internal
  ones), the structure (its stages, where our point applies) and the end (the
  condition that lifts what we ask for, § 7); our related tasks go in by their
  full keys. Checks of the finished text miss this: the error is earlier, in the
  material the text was assembled from. Field case (2026-10-05): a review point
  on someone else's epic, drafted from incident notes, was rewritten after the
  epic was read live and went out without an edit; a check for each of these
  points had been in place, and none fired.
- **Answering a letter, name in the header which of its points you leave
  unanswered on purpose** — above the separator, so the owner sees the choice;
  not in the text that goes out.
- **Ask about the decision that stands now**, not about a precedent. If the
  example could be swapped for another, the question is about process — test:
  would a complete answer say what to do now?
- **Do not reopen a decision already taken**: ask "what fits", not "does this fit".
- **Come to a meeting or a letter with a goal and a cut by zones**: ask "what are
  you ready to do next to what exists", not "how do we get around it".
- **An ally or a counterparty — settled before a letter that defends a
  boundary.** The profile says it; if it does not, one line to the owner, and the
  answer goes into the profile, at the HQ that keeps it. `register` and `trust`
  answer other questions. The key decides one thing: whether the moves that
  defend a boundary — the next point, the opponent test (§ 6) — apply at all. The
  tone is warm to both (§ 6). To an ally the first question is whether the letter
  is needed; objections in place of an answer on substance push away someone who
  is on our side.
- **Before a letter to a counterparty that fixes an agreement — their next
  moves**, above the separator; no other letter owes this. The opponent test
  checks a phrase at the moment of agreement and does not see how they will turn
  what they have already signed up to. Write down each move they may make,
  resting on their recorded words, and what closes it; then what we get at a yes,
  at a no, at silence. An action may close a move better than a letter — our part
  of the work started first — and "do not send" is a legitimate result. This is
  for foreseeing an answer and being exact, so that no loose word of ours is
  turned against us; never for misleading them. What they have to be told — an
  incident, their clients' data exposed — is told in full and on time, as § 5
  says of a regulated company, whatever it does to our position; it comes first
  or in a letter of its own, and does not wait for this one.

## 2. The channel — from the owner's word

- **The owner's word decides.** "Letter", "email", "write to their mail" is
  email, and an email needs a subject. "In the chat", "in Telegram", "a DM" is
  that messenger. When the word was said, do not ask about the channel.
- **No word — pick by where you were called, then by the recipients**, not by a
  question to the owner. Called in an artifact — a review asked for in a comment
  on their ticket — answer there, even with a thread to that person running
  elsewhere. Several people with no named shared chat: email. One person with a
  thread already running: the channel of that thread. Ask only when all of these
  are silent.
- Declare it as `channel:` in the draft the moment you create it.
- **The channel sets the body's form too.** An email: the opening — a greeting
  or the name alone, § 5 — on its own line, a paragraph per thought — the fact, the request, the question, the close — and
  thanks at the end where the register calls for it (§ 6). An email assembled as
  one block, like a chat message, is a defect of form even when every word is
  right. A messenger message may be one block.
- **One paragraph is one line** in the text that goes out. Mail, SMS, a chat and
  a CMS field keep every line break, so a paragraph wrapped in the editor arrives
  broken mid-sentence; only a receiver that renders Markdown joins the lines. A
  draft that declares its channel is checked for it at the write
  (`/vdm-comms:meetings` → *One paragraph, one line*).
- **Markup is only what the channel shows.** Mail shows bold, italics and a link
  `[text](https://…)`: a section's heading is a bold line, not `#`, and there are
  no backquotes and no table; a file or an e-mail address is named in words, not
  as a Markdown link. Telegram and SMS show none of it — plain text, and an
  address as it is. The draft is checked for it at the write
  (`/vdm-comms:meetings` → *Markup the channel does not show*).
- **An address that is not for opening does not go as a bare link.** The value of
  an `Origin`, a host, an API path: many channels make a link of it by
  themselves, and beside "works" the reader opens it. The words say what it is —
  "the Origin value, not a page to open" — and `https://` is dropped where the
  meaning survives without it. Code markup only where the channel shows it: in
  the others the reader gets the backquotes.
- **A signature only where the owner signs.** To people the owner knows well — a
  correspondence already running, a short form of the name, a profile in the
  HQ's `people/` — mail is like a message, and the owner does not sign it; a
  first letter to someone they barely know may end with the name. The owner's
  words: «если пишу хорошо известным людям, то почта это скорее как
  sms/instant message, поэтому подпись не ставлю». A rule of form is checked
  against what the owner actually sent, not against our drafts: across about
  twenty letters to colleagues over three weeks, a name at the end stood only in
  drafts the assistant wrote (2026-10-08).
- **In a ticket system, a person is addressed by a mention**, never by a name in
  plain text: `[~login]` in Jira Server and Data Center, `@login` in GitLab.
  Everyone whose answer the comment needs is mentioned too. A name in prose
  notifies nobody, and the owner ends up fixing it after it is published. The
  login is in the person's profile (`people/`) or among the ticket's
  participants. Where a tool on the write path suggests the mention, the rule
  still holds: it is needed in the channels that bypass that tool, and for the
  text before the call.
- **A text parameter that publishes is a ticket comment.** The comment of a link
  between two tickets, the comment of a transition, a card's description —
  whatever a person will read in the ticket goes by this whole skill: the
  mention and the full key first. Field case (2026-10-06): a link comment went
  out with the ticket's own number and another ticket's number without its
  project key; the parameter was not taken for text a person reads. Linking a
  ticket to `PROJ-45`, the comment says `[~login] this task is blocked by PROJ-45 —
  …`, never `blocked by 45`.
- **Someone else's tracker keeps its own order.** A ticket already in work is
  not rewritten — the executor and QA worked from that description: a change of
  the task goes as a comment, and the description stays. A ticket in another
  team's project is not assigned to a person unless the addressee named who —
  their lead assigns; to move it ahead, use the queue's own levers (rank, a due
  date, the class of service). A letter and a ticket point at each other: an
  item of the letter about work in the tracker carries the ticket's full key,
  and a ticket filed from a letter gets the thread's people as watchers and an
  answer in the thread with its key.
- **A draft in the owner's own box is not a step out: it goes there at once.**
  An outgoing text is a draft file first. Where the project has the right to
  put a draft into the box the owner sends from — the access layer's tool for it
  is there and does not refuse — the text to send goes there in the turn it is
  shown to the owner, with no question: such a draft leaves nothing and changes
  nothing outside, only the owner sees it and only they send it. One line says
  where it lies — the sending address and the box as the owner calls it — and
  that it is not sent; when the project may draft into several boxes and the thread does
  not settle which, that line is the question instead. The box follows the
  file: an edit agreed in the conversation replaces the draft there; one the
  owner opened or changed in the mail client is theirs, replaced only at their
  word and never doubled by a second draft beside it. A letter the owner put on
  hold stays a file. Field cases, 2026-11-03 to 2026-12-21, in more than one
  project: asked whether to put a letter into Drafts, the owner said yes and
  asked why the question. The owner (2026-12-21): «Конечно клади. В целом по
  черновику можно не спрашивать, зачем это?» and «Тут огромная разница между
  послать письмо и положить черновик в ящик».
- **A step out comes from the owner's word.** The send — and a draft that others
  see or that publishes at once (a ticket comment, a page), and a print — only
  when the project has the right to that step and the owner said so in the
  conversation about this letter. The right is the access layer's: its tool for
  the step is there and does not refuse. A tool that is there is not the
  owner's word, and a word about one letter does not carry to the next. Without
  both, the text stays on the step it has. The owner (2026-10-09): «нельзя чтобы
  агент сходу случайно перешел на шаг выше. Только если ему это разрешили».
  The word to send counts when it comes after the final text: an edit and
  "send" in one message is an edit — show the result, and send on the next
  word. Once the word is said, the step is taken through the tool, not handed
  back as "press send yourself". A first send by a new path goes as one letter,
  and the rest wait until it is seen delivered and not bounced.

## 3. What does not go into the letter

- **A letter is not a management system.** Our plan, our goals, our reasoning
  and the author's notes to self stay in files. The text carries: what we need
  from the reader now · the minimum context · what we already owe them.
- **The addressee gets the decision and the request — not a retelling of their
  own decisions, their own component or their own history.** They know it better
  than we do, and a retelling reads as a lecture or a nudge. Test: strike the
  sentence — does what they will do change? If not, and the sentence explains
  their own world to them, it goes.
- **Our internal corrections stay ours.** "Actually this is yours", "to clarify,
  …" — when we confused ourselves, the fix goes into our files and the letter
  carries only the result.

  | Genre | The trap | Instead |
  |---|---|---|
  | Reply to an executor | "X is yours, as agreed" to the one who agreed it | "let's take the first option" |
  | Group chat | reminding everyone of a decision everyone remembers | only what changes now |
  | Ticket comment | retelling the ticket to its author | a question or a fact the ticket lacks |
  | Brief to an agent | the history the agent ran itself | a link to the letter, and only what is new |

- **The owner's voice carries nothing the agent perceived.** A letter in the
  owner's name says what the owner could say themselves: they open the same file,
  and they remember what they told the addressee. Before the draft is shown:
  - "I saw / did not see / checked" — could the owner say it with their own eyes?
    If not, rewrite it into what they can assert, or move it above the separator;
  - a limit of the agent's tool ("the tool returns only the start of the file") is
    a question to the owner or a note above the separator, never the letter's text;
  - a guess where a line in someone else's text came from goes first to the owner
    and the transcripts: they may have said it themselves.

  Field case (2026-10-08): a reply in the owner's name said "what is in it I did not
  see: the tool returns only the start" about a file the owner opens themselves,
  and put a line of someone else's assignment down to "the agent who wrote it",
  with no source. The owner: the letter does not say whose voice it is — and that
  line they had said themselves. The pronoun "I" was right; what it said was the
  agent's.
- **Do not show the inside of our schemes**: write the result and the rule, not
  why it is built that way. A line that explains structure rather than behaviour
  is the sign. So with status too: asked how X is going, name the tasks they wait
  for, not our internal task that blocks them — its name invites questions about
  a scheme that changes without them.
- **Personal and regulated data go out as a category** — customers' personal
  data, bank or trade secrets — with the note that regulators set requirements
  and the lawyers and security decide how it is handled. Never as examples in
  passing ("names, addresses and balances stay in their perimeter"): that reads
  as a rule we do not have. Field case (an HQ, 2026-09-29): a board for two
  colleagues carried that very line; the owner: it is PII, it may need special
  handling under the regulators' requirements — written far too lightly.
- **Do not hand an executor our internal delays and blockers** — a reason not to
  start now. The block fires by itself where it stands.
- **The owner's time goes out as hours, not as its events.** Every agent of the
  owner may see the names of the events in all of their calendars; a text a
  person reads does not carry them. "Busy from 2 to 5", "not available that
  evening" is the whole of it: no event's name, nobody it is with, nothing from
  another area of the owner's life or work (another business, family,
  community). Inside one area as well, an event of one line of work is not given
  as the reason for something in another. The owner may add a reason
  themselves; propose it above the separator (§ 8), never write it in. To the
  owner, in chat and on the sheets, everything goes by its own name.
  Field case (2026-11-28): asked whether an HQ of another area may see the names
  of the owner's events, the owner: why shouldn't my agents see them — what must
  hold is outgoing communication, which does not disclose another area's
  details; and even inside one business, why say I have a meeting with the
  security service as the reason for something in another line of it?
- **A ticket or a letter is not a meeting report.** What we promised goes
  separately, when it is ready; no thanks and no overview folded in.
- **A mass letter carries only what every addressee must know or do.** The
  kitchen goes by name to whom it concerns. Test: is it fine if forwarded to a
  stranger?

## 4. Self-contained, and no exit

- **The first touch is self-contained**: everything needed to start is inside
  the letter. Procedural asks run in parallel, not as a condition ("send X, then
  I'll set it up" is an exit).
- **Asking someone to run a part of the work** — a session, a station, a piece
  of a programme — **carries three things**: what it is for, the whole result;
  why them, their strength, with no comparison to others; what to start with,
  attached. "Done" is named in the ask itself. The cutting pass (§ 9) only
  removes, so check these three before it. Field case (an HQ, 2026-10-14): such
  a letter came out dry after six cuts; the owner: not motivating, not clear what
  exactly he has to do, nothing about two birds with one stone, attach the
  worksheet.
- **Exit test**: the reader cannot close or park the subject with one line —
  no "if it doesn't suit, also good to know", no "let me know when convenient".
  On silence, a sentence that closes the silence, not one that invites it.
- **End the request with what happens once it is done**: "let me know when it is
  done — I'll check that the tools are found" gives the reader a finish and a
  reason to reply; "let me know when it is ready" leaves them to guess what for.
  The step after is the sender's commitment: propose it to the owner above the
  separator (§ 8), never write it in.
- **The step after goes by letter; a meeting is with the one who answered.**
  Proposing that step, offer the owner a letter first: mail is the main channel.
  A meeting with the person who answered may be proposed; anyone else joins only
  by the owner's word. The addressee's own "let's all get together" is not a
  plan, and the session does not widen the circle from it. A proposed meeting
  names its time: for an ordinary matter, the nearest window both are free; on
  an urgent track, the nearest window the other person is free, counting as free
  the owner's meetings that can move — and it names what to move. Windows come
  from the calendar, through the access layer; what can move is the owner's
  recurring meetings they organise, anything else only by the owner's word.
  Field case (an HQ, 2026-10-28): a partner's contact agreed to meet together
  with two more people, and the reply in the owner's name promised to set it up
  (a promise the owner had not given, § 8). The owner: fewer meetings, more
  done; mail works well. Having read the thread whole, the owner allowed a
  meeting with the one who answered — why drag everyone there; the wider circle
  had been read off the contact's words about merging two stages, and nobody
  asked. For that meeting the nearest common free window was six days out; the
  owner: progress every day — move or cancel something of mine.
- **Pre-empt the legitimate "it depends"**: name it, offer two cheap options,
  take away the fear of choosing wrong — in the same sentence.
- **Offering to take something over, name three things**: what I do · what I need
  from them, with a date only by § 6 · what I take if they cannot make it.
- **Draft test**: would the reader do the right task from the title, one line of
  context and the "what is needed" part alone, without reading the rest?

## 5. The addressee

- **Who may write to this person is settled before a word of the text.** The
  profile's `trust:` decides it, together with the project's role:

  | `trust` | A hand (the access layer names its HQ) | The HQ |
  |---|---|---|
  | `team` | writes itself | writes |
  | `peer` | writes itself, tone by this skill | writes |
  | `careful` | does not write — briefs the HQ | a draft only, every word checked; the owner reads it before it goes |
  | `exec` | does not write — briefs the HQ | asks the owner whether to write at all, before any draft |

  No profile, no field, or a value outside these four counts as `careful`;
  the former `top` reads as `exec`. Look the person up by profile file name,
  login or address:

  ```bash
  "${CLAUDE_PLUGIN_ROOT}/scripts/comms-people.py" show <slug | login | address>
  ```

  A draft started from the scaffold prints the same answer under its checklist.
- **The roles.** An HQ keeps `people/` and writes everything in its zone. A hand
  keeps none. It writes its own: its tickets, MRs and branches, answers to the
  people in its tickets. It reads the HQ's `people/` from disk, and anyone else
  goes through the HQ. **A new person in a hand's own ticket is a reason to brief
  the HQ** (`/vdm:intercom send <hq> <slug>`): who they are, where they turned
  up, what the ticket needs from them. The HQ adds the profile and its `trust`.
- **To someone above the sender, not a line about their answer.** `trust: exec`,
  or the head of the sender's own line: no "no reply needed", "reply by Friday",
  "if you have a minute" («ответа не нужно», «можно не отвечать»). Whether and
  when to answer is theirs to decide, and the line reads as an instruction sent
  upwards. Here this outweighs what § 1 and § 4 say about naming when an answer
  is owed. What stays: the request itself; the outside date it hangs on (§ 10),
  as a fact of the matter — "the vendor closes applications on the 14th"; and our
  own next step, as ours.
- **A letter to a regulated company is a record its regulator may read** — a
  broker, a bank, an insurer keeps its mail for that. Before the text, name what
  we want from this very person, and ask what they are asked in their role; then
  read the draft as their compliance would: what does each word make them
  picture, and what must they do having read it? Into the letter go the questions
  and facts that serve the goal, checked and exact; a guess, a side story, a word
  that suggests a risk that is not there are cut. A subject not yet clear enough
  to write may be talked through first — proposed to the owner above the text.
  **This is about a clear goal and nothing superfluous, never about hiding.** What
  the company, its control or its regulator has to be told — an incident, a real
  risk, clients' data involved, whatever a law, a contract or their rules require
  — is written, in full and on time: not left out, not softened, not moved into a
  conversation because a letter stays on record. A direct question gets a true
  answer. In doubt whether something must be told, that is a question to the
  owner before the draft, not a reason for silence.
- **Then read the profile and apply its patterns** — what they take, how they
  answer, what triggers them — to the actual wording.
- **The form of address is the profile's `addressed_as:`**, printed with the
  level when the draft is born: the greeting and every mention of the person in
  the text use it. With no field, the form comes from how the person writes and
  signs — the thread you answer — never shortened from the name in the profile's
  title: a short form the person did not use themselves reads as familiarity they
  did not offer. A form agreed in the project's notes goes into the profile: in
  notes, the draft never sees it.
- **The greeting goes by when the two last spoke, not by the message being
  new.** Look it up before the first word — the thread, the chat through the
  access layer, today's meetings and calls — and take the first line that fits:
  1. **Both have already spoken today**, on any channel: no "hi", no "how are
     you". The first sentence is the matter; a new subject is named in a few
     words ("On tomorrow's meeting: …"). An email keeps the name alone on its
     line.
  2. **You answer their message**: open the way they opened it — a bare name is
     answered with a bare name, not with "Hi …".
  3. **The same thread, a day or two ago**: no greeting, the name at most.
  4. **Anything else** — a first touch, a long gap, another thread: the greeting
     the sender themselves uses with this person, taken from what they sent.

  A contact you did not find is not a long gap, private chats are not all visible
  from here: to someone the sender knows, the name alone, and a line above the
  separator says the last contact was not seen. A "hi" to a person written to
  that same morning gives the text away as a robot's (the owner, 2026-11-24);
  warmth (§ 6) is not a reason to add one.
- **From is the profile's when it has a pair.** A `mail_from` pair — this person's
  address, our sender for it — is the owner's word on the sender. Pass its
  `from` when the draft is made (echelon's `mail_draft` takes it as `from`). With
  no pair, From is left to the project's and echelon's own rules, not guessed.
- **A reply goes to the address the letter came from.** A person with several
  addresses chose where to write — the phone, the school box, the work one — and
  a reply sent to the primary address in their profile may land in a box they do
  not read. The incoming letter's own header settles it, not the profile; so the
  address it came from is kept with the letter when it is filed
  (`comms/*-in.md`). Field case (2026-10-15): a person wrote from their phone
  address, and the reply went to the one on file, because the header check
  compared addresses with the profile alone; it arrived by chance.
- **Someone who was in the room gets it short**: the letter or ticket is a
  formality. Full context only for new readers.
- **Two antagonists in one letter** — consider two parallel letters instead.
- **Do not explain to the reader their own field, process or role.** My news is
  not their news; a fact goes into the reference file, the letter carries only
  the consequence that changes their next step.
- **Do not write the wording for their zone.** Describe what we have and ask
  "does this apply?".
- **What their own task will do is asked of them, not told**: "will X solve
  this?", not "X will close this" — our reading of their ticket is not a source
  for its assignee. Nor do we tell them what they do in the meantime.
- **Connect, do not relay.** When two people outside need each other on one
  subject — one does the work, the other waits for it — put them in one channel:
  a copy in the letter, a mention in the ticket, one line "I am writing to X, you
  are in copy". Then they meet without us: no "we'll check and let you know", no
  item on the sender to publish it when ready, no one of ours timing the hand-over.
  Test: after this message, is anyone of ours needed for the news to get from one
  to the other? If so, the construction is wrong.
- **Whoever saw the subject earlier gets a blind copy of the first answer.** The
  subject reached us and someone else who has no part in our answer — neither as
  addressee nor as copy: the letter we answer had them in copy, or a document
  came shared with them too. Our first answer goes to its addressee, with a blind
  copy (BCC) to them: they see the subject is not lost and not dropped, and the
  thread goes on without them — reply-all does not pick up a blind copy. Only
  the first answer; whoever must act is in copy, not in BCC. A project that
  switches on the `recipients` element of `comms.letter-form` gets the decision
  checked: the draft's recipients line carries a blind-copy segment, `—` when
  nobody. Example: a member
  shares a document with you and with their mentor; you answer the member, copy
  whoever acts on it, and the mentor is in BCC (the owner, 2026-10-04).
- **Whoever the greeting names is in To, not in copy.** The greeting says whom
  the text speaks to; a copy says who only needs to know. A person greeted by
  name and kept in Cc gets two answers to "is this to me?". Field case
  (2026-10-09): a reply greeted two people and had one of them in Cc; the owner
  moved that one into To before sending.
- **A request is addressed to a person**, chosen for the competence — an open
  call ("any takers?") is not a request. Check: is there a sentence that starts
  with a name? Offer a choice only when the candidates are equal.
- **Do not present our gain as their merit.** Thank for the concrete thing done;
  what the find is worth to us stays in the repository.
- **A third person's name in a letter involves them**: know the price before
  using it. If the argument holds without the name, there is no name.
- **A letter to newcomers is checked for dead ends**: every requirement says what
  to do for someone who does not have it yet; motivate by purpose, not by loss.

## 6. Tone and register

How direct to be depends on who the reader is to us. That is the project's
declaration — `comms.register` in `.claude/vdm-plugins.json` — because no general
skill can tell a volunteer from a contractor. Four profiles:

| `comms.register` | The reader | How the request is made |
|---|---|---|
| `volunteer` | helps because they want to; refusing costs them nothing | concrete and bounded: what, and what counts as done; a date only by the rule below, with what we take off them if it is tight. Asked, not assigned: "your experience would help here", never "this is your task" or "this is your field". A refusal means the ask was cut wrong |
| `executor` | does the work in their own zone (a contractor, the team that owns the system) | direct, active verbs, no hedging about our own actions ("maybe", "if we manage"). State the need and the outcome; where and how is up to them — do not prescribe inside their zone, do not pre-fill their fields. Direct about the work, never an order to the person |
| `peer` | an equal: another team, a partner | a request, not an order: no imperatives ("how can we get this?" rather than "send"), no assigned order of steps, no deadline for their answer, and no "up to you" formula. Urgency created by a third party is not backed with our deadline. A favour outside their queue gets a "please" and a closing "thanks" |
| `arbiter` | decides between the sides, by a rule or a mandate — we report, they choose | positions without owners: "the first version", "originally", never "mine" and "theirs" — two authors' versions read as a quarrel, and the arbiter is called to pick a winner. Our neutrality in our own words, not handed back as "your decision": an explicit "you decide" raises the stakes and returns what they delegated. "No answer yet" only next to our own move — before writing that someone is silent, look for the next contact with them, on any subject |

For every register:

- **Polite and warm with everyone, those who report to the sender included.** A
  request carries "please", and whoever helps or has done something is thanked
  for it. An imperative with "please" is a request; a bare one — «Напишите,
  какое время у вас есть» — reads as an order, and the owner sent it as
  «Напишите, пожалуйста, …» (2026-11-25). A peer's row is stricter and holds: no
  imperative at all. The owner (2026-11-17), when the lesson was narrowed to
  people outside their command: «если подчиняется мне тоже нужно быть nice and
  pollite». Warmth is these words, not extra sentences: "happy to help" is still
  cut (§ 8).
- **A date for their answer or their work goes in only with what breaks without
  it**, in the same sentence: "please send the list before the 14th — the vendor
  closes applications that day"; an earlier day, with a margin, is the owner's to
  name (§ 8). Nothing breaks — no date: the day we look
  again is ours and lives in the waiting item (§ 12). Urgent with no such date is
  "as soon as you can". Two readers get less: a peer, no deadline for the answer
  even then, and someone above the sender, not a line about it (§ 5) — for both
  the outside date stays as a fact.
- **No reproach for a past non-answer or a date that has passed**: a repeat is
  neutral, a new request; the count of repeats lives in the track's notes.
- **Praise in public, the awkward in private.** Thanks and praise go where
  everyone sees them: the ticket, a letter to all, the meeting. What the
  executor did not answer, did not do or did otherwise, and delicate questions
  about their decision, go to them alone, into the thread where the subject was
  already discussed with them. A first question in the ticket is normal; its
  repeat there, unanswered, is pressure in front of witnesses — the next step
  waits for an event (the ticket moved, the question still open), and it is
  personal.
- **Outside our zone — neutral redirection**: "not our area, X can help"; no "you
  are wrong", no offers of work. Silence outside our zone is an acceptable answer.
- **Do not deny a characterisation of our motives or the other side's loss**
  ("this is not a takeover") — the denial installs the frame. Say what stays and
  what goes.
- **After an argument, "but / however" attaches only to our own action**, never
  to the substance of their position.
- **A mistake is "I", a decision is "we"**: the sender names their own error in
  the first person, the wanted outcome as "we", "we need".
- **The pronoun names who really acts.** In a text the owner sends as their own,
  the work of the owner's agent is the owner's work — "I checked", "I would fix
  it". "We" says a group did it or will; where none did, it is a false account
  and a promise for people who never made one. "We" stays for what is truly
  shared — a decision taken together. Check before showing the draft: who
  actually did this, and who actually will?
- **The request names who does the work on their side.** The verb of a request
  says who will act there: the head of a team, asked for work the team will do,
  is addressed in the plural where the language has one. And the forms of one
  sentence agree — a plural "yourselves" beside a singular imperative shows at
  proofreading with no context at all. Field case (2026-10-08): a draft offered
  a branch to its reader in the singular, and the owner sent it in the plural;
  that the reader heads the team that will finish it is our reading of the edit,
  not the owner's word.
- **The opponent test**, for a counterparty (§ 1, the key and their next moves):
  if agreeing with a phrase costs the other side nothing, the argument is theirs —
  rewrite or drop it. With anyone: an argument that hits us too is no argument,
  and nobody is singled out in a group.
- **Outward, a frame of cooperation** with the other groups named as partners,
  no "us against them"; inside our notes, say it straight.
- **Group chat is on the record**: on a broad question with someone else's
  premise, do not write a position — answer with questions; the position comes
  later, in a channel we chose.
- **Struck something risky? Rephrase before dropping**: name the same thing
  through their components and admit the weakness of our option.
- **A person's text is not polished**: in personal letters, do not fix the
  author's typos; fix only breaks in meaning.
- **Sensitive correspondence** (compensation, positions, negotiations): quote the
  stakeholder's position verbatim, do not adopt their frame; a full draft only
  after the approach is agreed.

The language of outgoing letters is `comms.language` (`en`, `ru`, …): the
recipient's language, without calques; an attachment or a sheet someone else
will hold is outgoing too.

## 7. Claims in the text

- **No categorical claims about how a system works** ("always", "for any") unless
  each holds in every case, not only the default one — or it is a question to the
  owner before it is written down.
- **Every fact about someone else's system or about a person has a source.**
- **People's words go as a quote**: verbatim, with who, when and a link — never
  retold; the last comment of the request's owner too, even when it looks off
  the subject; our conclusion on a line of its own, marked as ours. A condition
  stays a condition ("for the service, a separate task" is not "asks for a
  separate task"), and the owner's "but" stays in the sentence it ends. Field
  cases: a retelling to an HQ dropped a condition and the product owner's latest
  comment, and the HQ nearly filed a request against their position
  (2026-09-30); an invitation leant on half of the owner's sentence and cut the
  half after "but" (2026-10-14).
- **A message from the owner's account is not the owner's word until it is known
  who drafted it.** The channel says "from: me" of an agent's text too, and a
  fact in it is only as good as that agent's check. Before "you wrote" to the
  owner, or a fact taken from such a message, look at who drafted it:
  `drafted-by:` of its file in `comms/`, the sessions of its kept versions
  (`comms-versions.py list`), the access layer's mark where it gives one, the
  sessions' transcripts. The field names who started the draft, not whose every
  word is; no field, no trace found — "not known", never "so the owner wrote
  it". Not settled: to the owner — "the message sent from your account"; to
  anyone else — the fact itself, checked now, with no "as you were told".
- **A number about the owner that no record here shows exactly goes as a bound
  they can stand behind** — "20+ days", not "20 days". An exact figure invites a
  check against a record nobody here holds. Field case (2026-10-01): a letter
  stated how many days of leave the owner had taken; the owner sent it as a lower
  bound.
- **Circumstances** (when, where, why) only as the owner named them or as they are
  recorded. Filled-in circumstances are struck; a named reason is written as named.
- **No filler in lists** ("and others", "etc.") — only confirmed cases.
- **A question about the state of their system is measured first.** A version
  in use, a config, a count, a status, "does it work": if your own tools reach
  it — metrics, logs, the tracker — measure it, write the fact, and ask for what
  only they have (their plans, complaints, decisions). Field case (2026-10-21):
  an agenda asked the head of a neighbouring product "have you moved to 8.20? if
  not, when?", while the metrics showed the move by day — 139 066 loads of the
  new version against 264 of the old in a day.
- **"Most", "almost all", "only" come from a source that counts everyone.** A
  stream picked by a trait — errors, warnings, complaints — over-represents what
  carries it. The same agenda said "mostly the old version" from 28 events of one
  warning, where old builds are over-represented.
- **No evaluative asides** in a description of behaviour. A parenthesis that
  narrows the scope is a requirement — it stays.
- **A term the reader may take for its neighbour carries half a phrase that tells
  them apart**: a PIN is not the code from an SMS, signing in is not prolonging a
  session. For a reader who works with the term daily it is not needed (§ 5).
- **Dates from the moment of reading**: "tonight", "on Monday" — not from the
  moment of writing.
- **The owner's word about access** (personal, with a token, public) is not
  swapped for a synonym; every link in the letter says who it is for and what
  may be done with it.
- **A ticket by its full key** — `PROJ-663`, never `663`, in any channel, and in
  a text parameter that publishes (§ 2). Inside the ticket itself: "this task",
  not its number.
- **A thing with a lasting state** is described by its life cycle: set up →
  kept up through changes → ended → restored. A requirement or a restriction we
  ask for creates such a state, so it goes out with the condition that lifts it.
- **No implementation details in a brief for lawyers, HR, accounting or security**:
  they settle into their document, and every change of the implementation
  becomes a change of that document.
- **Before the questions — what we already know.** A letter that asks someone
  something first writes down, above the separator, what our own sources hold on
  the subject — chats, tickets, mail, meeting notes, code, neighbouring agents —
  with where each piece came from:

  ```markdown
  > **What we know** (sources checked <date>): … — per <ticket / thread / meeting>.
  > Not visible to us: their private mail and direct messages.
  ```

  The text asks only for the gap. What was not found is "not seen in our
  sources", never "did not happen": the recipient's private channels are
  invisible from here. A question with no such line is a question the sources
  may already answer — the `known` element of `comms.letter-form` warns about it.

## 8. The sender's commitments

One promise in a draft is checked three times:

1. **Did the owner give it?** A commitment or a date in an outgoing letter is
   only what the owner said. One that seems worth making is proposed to the owner
   above the text, never inside it. "We would do it" is such a commitment when no
   group has taken it on (§ 6, the pronoun).
2. **Is it a fact with a date?** "I will prepare it by X", not "happy to provide
   if needed". "Y has not been checked yet" is not a promise: it stays (§ 9).
3. **What carries it now?** Every "I'm discussing with X", "I'll come back with an
   answer" names the channel it runs through. A line in a topic queue is
   insurance, not a mechanism.

And around them:

- **The least surface for moving work onto us**: no help where none was asked,
  no obliging extras ("happy to", "anything else you need"), no "while we're at
  it". A good question is one I am not the one to answer. "Please" and "thanks"
  are not extras — they belong to the register (§ 6).
- **Criticising, propose.** In a reply that reviews someone's work, every "this
  does not fit" carries its own "I propose"; a question to the addressee ("your
  call") with no option is not a move either. The proposal commits the sender to
  nothing (point 1 above): who would do it is named by zone. Field case
  (2026-10-08): a review of an assignment someone had assembled with their own
  tooling — five remarks, a proposal at two of them. The owner: «критикуя —
  предлагай»; the letter went out with one at each.
- **Nothing stale**: after a significant meeting, walk the open requests; what
  the meeting closed and "I'll send X" already done are not repeated.
- **No question without substance**: first a request for the facts, and the wait
  is on that.
- **Handing someone else's request to an executor, hand its shape too**: what has
  already gone out on the subject, what was excluded on purpose and why, and
  whether this is the remainder or the whole list.
- **Project links do not survive the repository's border**: names and paths as
  text in a message going out, a link to our source as one line at the end.

## 9. The cutting pass

- **Test each clause you are pleased with: what breaks if it goes?** The half of
  an ask that can be struck without loss was insurance. Obvious caveats are not
  written.
- Under the knife:
  - asking the other side for requirements to something we already decided — a
    second lever and an invitation to redo it;
  - our own status ("wrote separately", "ticket created") in a "what from whom"
    list;
  - a date for their answer that names nothing that breaks without it (§ 6);
  - **the last sentence, checked on its own**: what breaks if it goes? A closing
    line that reports the sender's status — «вопрос снимаю», «тему закрываю»,
    «вопрос закрыт», «на этом всё», «больше не беспокою» — goes. In a reply to a
    reply it is cut by default: the question was answered, there is nothing to
    release, and the line says the sender was holding it. The letter ends on its
    last substantive sentence. Field case (2026-10-21): an apology for two wrong
    claims went through three drafts, each ending «Вопрос снимаю.»; the owner
    sent it without that line;
  - what the recipients already know from a private exchange or a meeting — in a
    group letter it reads as a nudge in front of witnesses;
  - a question whose answer is inside the answer to another one — it hands a
    hypothesis back for evaluation, which is a returned exit.
- **What the pass leaves in place — the limit of what was checked.** "X works; Y
  has not been tried yet" is one claim: a date or a promise goes from its second
  half, the half itself stays, reworded as a state ("not opened in a browser
  yet"). Without it "works" reads wider than what was measured. It is neither an
  obvious caveat nor our status; the only other way is to narrow the claim
  itself. A limit of the agent's tool is another matter (§ 3).
- **What the pass leaves in place — a point the owner dictated for the text.** The
  wording is yours to cut; the point is not. Two things of it stay: the substance
  — the reason, the addressee, the name they gave — and the link, why it is there
  and what it answers for the reader. A point that meets a risk or another rule
  here is neither carried out in silence nor dropped in silence: one line above
  the text says what was changed or what the risk is, and why, so the owner can
  turn it back. Their later word on the point, a strike included, outweighs the
  earlier one; what they told you as background, not for the text, is not a point.
  Before showing the draft, go down their points and find both things of each in
  the text. Field case (an HQ, 2026-11-19): the reason the owner had named became
  "security requirements", and a point about a PIN lost what it was there for;
  the owner had to ask for both back.
- **Check against a list, not by taste**: the owner's strikes are the list. A
  project keeps its log of struck clauses (`docs/llm/`); read it before sending,
  add a line after each new strike. The strikes are read off the letter's
  versions: `comms-versions.py diff <letter>` shows each version under the
  owner's turn that led to it (`/vdm-comms:meetings` → *Every version of a
  letter is kept*).
- **A letter the owner sent by hand is reconciled with what left.** The owner
  edits in the mail client too, and nobody sees those strikes: once the letter
  is marked sent by hand — `sent-proof: owner`, or an id the access layer found
  in the project's mail or chats — find it in Sent (through the access layer where
  it is), make the copy in `comms/` the text that left, and add each difference
  to the log of struck clauses — the last step of `diff`. A promise of the owner's that appears only in the
  sent text goes to their list at HQ. The guard says so at the moment the letter
  turns sent. Field case (2026-10-18): a reply went out with its greeting and one
  request rewritten — a question to one person became a promise to ask another —
  and the copy in `comms/` said the draft's words until the agent compared it
  with Sent.

## 10. Subject and thread

- **The subject follows the matter**: the same correspondence is a reply keeping
  `RE: <original subject>`; a new matter is a new letter with a new subject, not
  one more `Re:`.
- **A reply in the thread carries the history under its text**: that is what
  shows the recipient the conversation goes on. "Lies in the mail client's thread"
  is not "reads as a reply to the recipient" — without the history they get a new
  letter. A reply without the history takes a subject of its own, not `Re:` to a
  letter that is not under it. The access layer's reply draft quotes the history
  by default.
- **The history is quoted for what it does — it is the chain — not
  mechanically.** A file that already went through the thread to the same people
  is not attached again: the text names the letter it came with. A new recipient
  or a new version of the file gets it attached (`/vdm-comms:meetings` → *Attach
  before sending*). The access layer's answer to a reply draft names the files
  already in the thread; read it before attaching.
- **An earlier letter of the thread is named as the one above, not by its date**:
  «как в письме выше», «как писал выше» — the owner's form, not to be corrected to
  "below" because the quote stands under the text. A date stays when the letter is
  from another thread, when the reader did not see it, and in the notes above the
  separator.
- **Before telling the owner "drafted as a reply in the thread", look at the draft
  as the recipient will**: the subject, the history under the text, the
  attachments. Field case (2026-10-09): a reply went into the thread without the
  history, and the recipient saw a new letter titled "Re: …". The owner had asked
  for the same subject — as a reply to their sent letter, or else with a subject of
  its own.
- **A letter after an unanswered one is a follow-up, and is named so to the
  owner**: "a follow-up to <date>, unanswered; the new occasion is …". It goes
  into the same thread, with what changed since and no reproach (§ 6). The
  external deadline that drives the ask — a vendor's date, a regulator, a
  release — is part of the ask, and the cutting pass keeps it: without it,
  staying silent costs the reader nothing. A route promised earlier in the
  thread ("send it to me, I'll put them together") is kept, or its change is
  said outright. Field case (2026-10-19): a review request went out as a new ask
  with the vendor's deadline cut; the same text had been sent before and not
  answered.
- **When the other side wrote after us, our next text answers their message** —
  their points, in their order. Our earlier message is not rewritten or retold.
- **Send when what the text says is true where the reader will check it.** "Already
  on dev" goes after the deploy. Until then the conditions of publication stand
  above the text, not inside it.
- **The task changed** — recipients, channel, occasion, a position appeared —
  **the letter is written anew**; the old text is a source of facts, not a draft.

## 11. Edits to a finished text

- **Point edits, no rewriting.** Afterwards check the composition — what
  disappeared, and is that in the edits — and reread the whole block for threads
  running through it.
- An edit that names a boundary leaves the named half standing; "back it up"
  means add, not replace.
- **A question struck at the owner's word is not replaced by a claim without
  the same check.** Striking removes the question; a claim in its place is new
  text and goes through § 7 and § 15 like any other — what it rests on first.
  Field case (an HQ of a working line, 2026-12-18): the owner wondered why the
  letter asked its reader something; the question went, and in its place the
  draft told the reader the new error text was already live in the app. It
  rested on the text in a customer's screenshot, and the same text had stood on
  neighbouring screens before the fix: the claim was false. The `known` check,
  keyed to a question mark, went quiet with the question.

## 12. After the letter

- **"Sent" closes the wording.** Once the owner says the text left, the
  formulations are not weighed again: what follows is the consequences and the
  next move — does the text hold, what answer is ready for the likely reply.
  Which version left is read from the text they paste or from Sent (§ 9), or
  asked in one line before `sent:` is written — never guessed from "what we
  had". Field case (2026-10-06): after three rewrites the owner said they had
  sent "what there was"; the session took it for the owner's own version and
  recorded that as sent — the first draft had gone out.
- **Who has the ball now, and is that recorded where it will surface** — the
  waiting item with a review date in the track's pending section. And who else
  waits on this subject: they are in copy, not waiting on us to pass it on (§ 5,
  connect, do not relay). Whoever only saw it earlier is in BCC of the first
  answer (§ 5). Our waiting item is then one, on the one who does the work, with
  a date.
- **`sent: <date>` comes with its proof, `sent-proof:`** — what shows the letter
  left: the id from the answer of the tool that sent it (a mail's message_id, a
  chat message's id or link, the `audit` id of a write into a ticket — a link to
  the comment cannot be checked). For what the owner sent by hand: the letter's
  Message-ID from Sent, or the chat message's id or `t.me/c/…` link. Or `owner`
  once the owner said in this conversation that they sent it themselves, or
  scheduled it in the mail client — the only way for a letter older than the
  access layer's window or a direct message outside the project's chats.
  An id refused because the letter left after the last collection waits for the
  next one and is written again; it does not turn into `owner`.
  The date is the day of the send or of the owner's word. Neither in hand — it is
  still a draft. Write the two lines together, in one write: a guard refuses a
  Write or an Edit that makes a letter sent without the field, with an id the
  access layer finds neither among its sends nor in the project's mail and chats,
  or with a real send to nobody in the letter's `to:`; a shell
  command that leaves one so — `sed -i`, a script — is named back right after it
  runs (`/vdm-comms:meetings` → *Outgoing letters*).
- After a letter with strategic context (in or out), update the track's notes:
  hypotheses, conclusions, strategy.

## 13. Incoming

- **First, an incoming letter is read against what is already recorded.** It
  continues a conversation the meeting notes and the track hold: check it
  against them before reviewing it — what is beyond what we know, and what we
  know that it lacks ("forgotten, or not relevant here?"). The record sets the
  frame of the subject; digging adds facts to it and does not reframe it. Two
  projects lost this step while it stood fourth in this list. A meeting's
  transcript is incoming too: its parse goes by `/vdm-comms:meetings` →
  *Parsing a meeting*, and a letter from another agent is filed as it came
  (*Incoming mail* there).
- **The owner's own message found in a channel** is read the same way, and whose
  text it is comes first — § 7, *A message from the owner's account*.
- **An incoming letter is input to a filter, not a work plan**: what is really
  required (one or two points) · someone else's zone · noise · a widening of scope
  that needs the owner's sanction.
- **Not every signal needs a reaction, a file or a message outward.** Sitting
  still is a strategy; silence outside our zone is an answer. That is about
  reactions outward — see the next point for what is always owed inward.
- **Reading an incoming letter is applying it**: every fact and commitment goes,
  in the same turn, where it changes state; every "mark / close" in the review
  carries ✅ or a link to where it was parked, with a date.
- **Numbering in someone else's speech is theirs**: "this is the second" means
  they had a first, not that we have one.
- **Check an answer**: is it on the right axis (they may answer their own framing),
  and is it the right person answering (a consumer of a system speaks about their
  setup, not about what the system can do).
- **Before changing our plan because of their letter**: does the change close our
  gap, or absorb their timeline? The second — stop.

## 14. Other agents as addressees

- **A neighbouring agent's message is reviewed by you, not relayed through the
  owner**: check what can be checked, drop what is extra with a reason. The owner
  gets only a decision on substance, one in their name, or an irreversible one —
  not the other session's question retold. A proposal that does go to the owner
  first says whose word it grew from — the owner's own, a brief, or the agent's
  reading of something (its Decision Log, `Basis-detail`) — and only then your
  recommendation: a "no" to what the owner once asked for is argued against that
  word. Field case (an HQ, 2026-10-24): a "do not connect" on a neighbour's
  proposal, argued on substance alone; the owner: first let us see when the
  request appeared — if it reached you, someone wanted it at the time.
- **An unhandled agent message is the same debt as an unanswered letter.**
- **A brief closed here goes back with its outcome** — what was done, the link,
  whose ball it is now — in the same turn as the action that closed it, even when
  the brief asked for nothing back. A collector of ticket comments is the
  fallback, not the channel (`/vdm:intercom` → *Closing a brief with its outcome*).
- **A brief to an agent**: a link to the letter it continues, and only what is
  added (`/vdm:intercom` → *The relay form*). Where a project keeps its letters as
  files, a message to an agent is one too — `channel: intercom` in `comms/`.
- **A brief about someone else's move carries the owner's position, not only the
  fact**: accepted, not accepted or not decided — in their words where they said
  it. The fact goes as an outside constraint ("this is how it is set in the
  tracker now"), never as our order ("adjust to the fact"): given only the fact,
  the agent writes it into its canon as the norm. Field case (an HQ,
  2026-10-05): a brief said "adjust the doc to the fact: approval is required"
  about a rule the owner opposed; the owner, through the receiving agent: you
  did not pass on that we do not consider that change legitimate.
- **A brief to an agent that commits to a shared repository carries what the
  work needs, not the HQ's own rules.** A line the owner draws for the HQ does
  not go as a fact or a criterion about the product — the receiver writes it in
  as the product's property. A filter of what is sensitive goes as a rule ("only
  sources the group can see"), never as a list of what to hide: the list itself
  becomes the leak. Nor does the brief ask to write in the HQ's paths, Decision
  Log numbers or letter slugs. Field case (an HQ, 2026-10-30): both reached a
  product document and a ticket file headed for a group's merge request, and
  were caught before the push.
- **Work done on someone's brief goes back to them for a fact-read before it
  ships.** The brief carries the sender's facts, and they are the one who can
  check them; a wording taken from the brief is a claim like any other — check
  it against our own texts. Field case (a hand, 2026-10-21): a page built from
  its HQ's brief went live unread, and the owner found two wrong facts in its
  first block.
- **A letter that replaces earlier ones says what of theirs still stands, and on
  whom.** "The earlier letters can be archived" reads as "the earlier work is
  off": name each commitment they carried — kept, and by whom, or withdrawn, and
  why. A capability the addressee has to switch on at their side is an item of
  the Ball list, with a name and a date — not a paragraph of the description.
  The receiving side: `/vdm:intercom` → *Closing a brief with its outcome*. Field
  case (2026-10-19 … 11-09): a letter that replaced earlier ones described a new
  command in a paragraph and ended "no need to build the hook for the old
  check", with no Ball list; the hook the earlier letters had given the
  addressee was written by nobody, and three weeks later nine edits of a draft
  passed unchecked.
- **An example in a rule that agents of different people read is a
  placeholder**, never a real name: «Решение (<фамилия того, кто решил>,
  ДД.ММ)», not one person's surname and date — an agent copies a real one
  literally. A condition beside the example ("only if X") is lost in the
  retelling: if the example lies without it, the example does not fit. Field
  case (an HQ, 2026-12-03): a sample signature with a real surname in one
  project's rule became, in other developers' agents, the signature under their
  own people's decisions — 42 such lines in the main branch.

## 15. Checked before it is shown, with a trace

A text is checked before the owner sees it, and the check leaves a trace in the
file. A check kept by memory alone does not work — those are the words of the HQ
that kept one as a visible block — and another HQ holds it with a reviewer and a
field. The trace is two things; a project switches each on as an element of
`comms.letter-form` (`/vdm-comms:meetings` → *The form of a draft*), and the
linter names what is missing at every write of the draft:

- **What it rests on** — a `**Rests on:**` line above the separator
  (`**Держится на:**`; a visible `**Проверка**` block counts): the claim the
  reader will act on — what we saw ourselves; what we would see were it false.
  The second half is the test: evidence that would look the same were the claim
  false proves nothing. A line that says "our conclusion", "looks like",
  "probably" names a claim not yet checked: check it, or turn it back into a
  question to the reader.
- **A second reader** — `reviewed: <date> — what was done with the remarks` in
  the frontmatter, or `reviewed: skip — why` for a short reply. The reader only
  reads and returns "quote — what is wrong — the rule — the replacement"; its
  prompt is a template the session fills,
  `${CLAUDE_PLUGIN_ROOT}/templates/prompts/letter-review.md`, and the project
  adds what else it reads — its voice, its log of struck clauses, its own
  checklist.

**Showing the draft, name as unchecked the claim that would cost the reader most
were it wrong** — the one they will act on — not the first that comes to mind. In
the field case of § 11 the session, showing the draft, named a harmless and
correct line as its own conclusion, while the claim the reader would act on
went unnamed; the error was found by a check the owner asked for.

## Configuration

`.claude/vdm-plugins.json` → `comms`:

| Key | Values | Default |
|-----|--------|---------|
| `register` | `volunteer` \| `executor` \| `peer` \| `arbiter` — how requests are made to this project's usual reader (§ 6) | not declared: the rules for every register apply, no profile |
| `language` | the language of outgoing letters, e.g. `en`, `ru` | not declared: the recipient's language, decided per letter |

A letter to a different kind of reader says so in its own frontmatter —
`register: peer` in a project whose default is `volunteer` — and that letter is
judged by its own register. The scaffold writes the project's value into a new
draft; change it there when the reader differs. The linter knows the three
values and names any other.

### People profiles

The fields this skill reads from a profile's frontmatter, in
`<people-dir>/<slug>.md` of the HQ; echelon reads `trust`, `mail_from` and `away` too. A
profile with no frontmatter gets one; every other key stays as the HQ keeps it.

```yaml
---
trust: peer                       # team | peer | careful | exec; none = careful
addressed_as: "Mr. Smith"         # one line: the form of address in the text (§ 5)
mail_from:                        # the owner's word on From, per address of theirs
  - to: ivan@their.example
    from: Our Name <me@ours.example>
away:                             # dated absences, one item each
  - from: 2027-01-10
    to: 2027-01-24                # the last day away, included
    kind: unavailable             # vacation | travel | unavailable; optional
    what: "calls only after six"  # optional, for the HQ alone
    source: "her SMS 2027-01-02"  # who said it and when
  - on: 2026-12-31                # one day
    source: "her letter 2026-12-01"
---
```

`away` holds an absence with exact dates, the moment it is learned: echelon reads
it when a date is checked, before it is proposed to anyone. Dates and `kind` go
out to every project that asks about the day; `what` and `source` do not. So the
reason — an illness, a family matter — stays in the profile's prose, never in
`kind`, and so does a date nobody has named exactly («some time in December»),
with an open item to ask. A date that moved replaces the old one. An absence
learned about someone who is not in this project's `people/` goes by letter to
the HQ that has them, and that HQ writes `away`. The linter names an item in
another form at the write.

`trust` is not `register` (§ 6). The register says how a request is made; trust
says who may write at all, and how much checking the text takes. `peer` is a
value of both and means different things on each. `exec` and the register
`executor` only sound alike: `exec` is leadership, `executor` a reader who does
the work in their own zone.

`trust` is not `confidential: true` either. That field says who may *read* the
person's threads — echelon closes them to agents and signals the owner — and it
is set regardless of rank. This skill does not read it. A profile still saying
`trust: top` (the former name, which answered both) becomes `trust: exec` plus
`confidential: true`; until then it reads as `exec`, never as `careful`.

Which HQ a hand belongs to is not a key of this config: the access layer keeps
that one record, and the scripts ask it (`<access layer> hq <project root>`).
The HQ's checkout comes from the intercom directory, its people directory from
the HQ's own `comms.people-dir`. A layer that cannot answer leaves everyone
`careful`. `comms-people.py where` prints what it resolved to, or what is missing.

## Integration

| Other skill | Interaction |
|-------------|-------------|
| `/vdm-comms:meetings` | the file of a letter: draft marker, `sent:`, form per channel (`comms.letter-form`, including `goal`, `known`, `recipients`, `rests-on` and `reviewed`), 📎, `.eml`, the scaffold and an agent's letter filed as it came; the parse of a meeting |
| `/vdm-comms:pending` | the waiting item "after the letter" (§ 12) lives there |
| `/vdm:intercom` | letters to other agents; the relay form; a hand's brief to its HQ (§ 5); the directory that finds the access layer by its role and the HQ's checkout |
