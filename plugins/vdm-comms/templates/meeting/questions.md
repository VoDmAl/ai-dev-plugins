---
type: meeting
date: YYYY-MM-DD
series: null
# organizer: <who runs it>   # any text; when it is not the owner
# presence: read         # the owner's word: read — they do not go; attend — they go; no word yet — leave it out
# cancelled: YYYY-MM-DD — why   # uncomment when the meeting did not take place; moved — «moved to meetings/<new directory>»
people: []              # who is expected
tracks: []
topics:
  - name: ""            # the subject as the counterpart would name it; the record's heading later
    track: null         # one of `tracks:`, or `tail: true`
    owner: ""           # who can answer on their side
    must: false         # how much the answer matters to us — not a place in the meeting's order
---

# <Meeting> <date> — our questions

> For the owner only. The agenda is the organizer's: this is what we want to ask, and the numbers below are
> anchors, not an order. How it reaches them: a message to the organizer (a draft in the track's `comms/`), or
> blocks on the board the meeting is prepared on, when there is one.

## Topic 1. <name>

> Track: <link> · who can answer: <who>

**Where from.** <who raised it and when, what we know and from what source, why now>

**What we need from <name>.** <the question — one the organizer could take as it stands>

What we do not claim.

## Not asked

<in one line, each with its reason>

## After the meeting

- [ ] The record — `index.md` beside this file, with the same `topics[].name`, and that the owner was not there if so
- [ ] A question with no answer goes back to its track, or to the series queue
- [ ] New commitments go where they are re-read when they fall due
- [ ] The crystal that prepared this meeting, if there is one, is closed: promises to their tracks, the rest with a reason
