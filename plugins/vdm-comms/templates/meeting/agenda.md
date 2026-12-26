---
type: meeting
date: YYYY-MM-DD
series: null            # the series slug, or null for a one-off meeting
# cancelled: YYYY-MM-DD — why   # uncomment when the meeting did not take place; moved — «moved to meetings/<new directory>»
# presence: attend      # the owner's word: attend — they go; read — they do not, and this file is questions.md; no word yet — leave it out
prepared: skeleton      # skeleton → draft → approved; who gathered it and when, in a comment here
people: []              # who is expected
tracks: []
topics:
  - name: ""            # the subject as the counterpart would name it — no position, tactic or ball status: this string is the anchor and the record's heading
    track: null         # one of `tracks:`, or `tail: true`
    owner: ""           # who holds the topic on their side
    must: false
    pitch: true         # said aloud at the meeting: pitch.md lists this name in its `topics:`
---

# <Meeting> <date> — the owner's sheet

<!-- Somebody else runs the meeting? Then the order is theirs: start this file from questions.md instead — our
questions, no part on running it — and name them in `organizer:`. -->

> For the owner only: the order, the owners, what to do when someone is missing, the warnings. Internal
> wording belongs here. What is said aloud is in [pitch](pitch.md); the reasoning and the branches in
> [prep](prep.md).

## If not everyone came

1. In the first minute — who is in the room.
2. A topic whose owner is absent is not taken: whoever answers for them is overruled by the owner later.
3. What is cut goes back to the queue at once.
4. The time freed goes to the next topics of owners who are present.

## If time runs short

The must topics go first and whole; the rest follow in order. A must topic that did not happen is a line of
its own in the record.

## Topic 1. <name>

> Track: <link> · owner: <who> · must / if time allows

**Where from.** <who raised it and when, what they saw, why now — in plain words>

**What we need from <name>.** <one action>

What we do not claim; which branches are not settled. The words to say are in the pitch.

## Not raised

<in one line, each with its reason>

## After the meeting

- [ ] The record — `index.md` beside this file, with the same `topics[].name`
- [ ] What did not happen goes back to the series queue
- [ ] What was decided goes to each track's notes, not as a copy of the record
- [ ] New commitments go where they are re-read when they fall due
- [ ] The crystal that prepared this meeting, if there is one, is closed: promises to their tracks, the rest with a reason
