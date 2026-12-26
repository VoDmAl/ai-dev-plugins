# People profiles

`/vdm-comms:letters` § 5. Read it before writing or changing a profile in `people/`, when an absence is learned, when a
lesson from a letter has to outlive it, when `trust`, `register` and `confidential` have to be told apart, and when it is not clear which HQ a hand belongs to.

The fields the skill reads from a profile's frontmatter, in `<people-dir>/<slug>.md` of the HQ; echelon reads `trust`,
`mail_from` and `away` too. A profile with no frontmatter gets one; every other key stays as the HQ keeps it.

```yaml
---
trust: peer                       # team | peer | careful | exec; none = careful
addressed_as: "Mr. Smith"         # one line: the form of address in the text (§ 5)
knows: [events, first aid]        # areas they know better than we do; who said it and when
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

## `knows`: what the person knows better than we do

Written when it is learned — from the owner's word, from what the person has done — with the source in a comment on the
line. The area names are the project's own. It is printed with `trust` when a draft is born, and the second reader (§ 15)
reads it too. With no field nothing is printed: "not recorded", not "a beginner". A value that cannot be read is
a `note:`, and `trust` stays as it was.

## `away`: an absence with exact dates

It is written the moment it is learned: echelon reads it when a date is checked, before it is proposed to anyone. Dates
and `kind` go out to every project that asks about the day; `what` and `source` do not. So the reason — an illness, a
family matter — stays in the profile's prose, never in `kind`, and so does a date nobody has named exactly («some time in
December»), with an open item to ask. A date that moved replaces the old one. An absence learned about someone who is not
in this project's `people/` goes by letter to the HQ that has them, and that HQ writes `away`. The linter names an item in
another form at the write.

## `## How to write`: the lessons of the letters

A section of the profile's body, `## How to write` or `## Как писать`: what the owner corrected in letters to this person
and will want again. It is printed with every new draft to them, up to 1 200 characters, so it holds rules, not stories.
Beside it come the owner's latest three edits from the project's own log of struck clauses (§ 9), found by the link to the
letter: one letter, one recipient. A card with `confidential: true` is only named, neither is printed; where the
card could not be settled, the edits are named by line number. A hand reads its
HQ's card, and a lesson for it goes to the HQ by brief.

## `trust` is neither `register` nor `confidential`

- **`register`** (§ 6) says how a request is made; `trust` says who may write at all, and how much checking the text
  takes. `peer` is a value of both and means different things on each. `exec` and the register `executor` only sound
  alike: `exec` is leadership, `executor` a reader who does the work in their own zone.
- **`confidential: true`** says who may *read* the person's threads — echelon closes them to agents and signals the owner
  — and it is set regardless of rank. This skill does not read it. A profile still saying `trust: top` (the former name,
  which answered both) becomes `trust: exec` plus `confidential: true`; until then it reads as `exec`, never as `careful`.

## Which HQ a hand belongs to

Not a key of `comms`: the access layer keeps that one record, and the scripts ask it (`<access layer> hq <project root>`).
The HQ's checkout comes from the intercom directory, its people directory from the HQ's own `comms.people-dir`.
`comms-people.py where` prints what it resolved to, or what is missing.
