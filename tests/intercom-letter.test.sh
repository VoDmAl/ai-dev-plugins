#!/bin/bash
# intercom-letter.test.sh — the letter itself: a reference to the one it
# continues, a body kept byte for byte, refusals that write nothing, one name for
# one letter.
# A part of the intercom suite; the fixture is tests/intercom-setup.sh.

set -u

# Scrub git's per-invocation environment before anything else. A test harness
# run from inside a live `git commit` (which is what a pre-commit gate is)
# inherits GIT_INDEX_FILE / GIT_DIR pointing at THAT commit — and every `git`
# call against a throwaway fixture then writes into the user's real commit
# instead. Measured 2026-09-22 on this file's sibling: one `git add -A` in a
# fixture replaced all 158 entries of the pending commit's index with 9
# fixture paths. The commit survived only because the objects were missing.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

. "$(dirname "${BASH_SOURCE[0]}")/intercom-setup.sh" || exit 1

ic_hops

echo ""
echo "== relay form: a letter references the previous one, never contains it =="
# The specimen: one relay in 318 letters (measured 2026-09-22) arrived as 64 KB
# with two levels of `>` quoting, 288 of 550 lines being re-transmitted text.
# Nothing forced that — every inbox is a sibling directory in one store, so the
# previous letter was readable by path all along. What was missing was a form
# for naming it.

( cd "$TMP/hop-a" && bash "$IC" send hop-b relay-one --title "Facts from A" >/dev/null 2>&1 )
eq "an ordinary letter carries no reply-to field" \
   "$(grep -c '^reply-to:' "$VDM_INTERCOM_ROOT/hop-b/relay-one.md")" "0"
eq "…and no blank line where the token was" \
   "$(sed -n '9p' "$VDM_INTERCOM_ROOT/hop-b/relay-one.md")" "status: pending"
says_not "…and no CONTINUES banner" "$(cat "$VDM_INTERCOM_ROOT/hop-b/relay-one.md")" "CONTINUES"

( cd "$TMP/hop-b" && bash "$IC" send hop-c relay-two --title "What B adds" --reply-to relay-one >/dev/null 2>&1 )
eq "a relay letter records the reference, qualified by identity" \
   "$(grep '^reply-to:' "$VDM_INTERCOM_ROOT/hop-c/relay-two.md")" "reply-to: hop-b/relay-one"
says "the banner names the previous letter and its title" \
   "$(cat "$VDM_INTERCOM_ROOT/hop-c/relay-two.md")" "**CONTINUES:** \`hop-b/relay-one\` — Facts from A"
says_not "the previous letter is NOT inlined" \
   "$(cat "$VDM_INTERCOM_ROOT/hop-c/relay-two.md")" "📤 **FROM:** \`hop-a\`"

out="$( cd "$TMP/hop-c" && bash "$IC" check 2>&1 )"
says "check shows what the letter continues" "$out" "hop-b/relay-one — Facts from A"

out="$( cd "$TMP/hop-c" && bash "$IC" chain relay-two 2>&1 )"
says "chain walks back one hop" "$out" "hop-b/relay-one"
says "chain prints where the link lives now" "$out" "$VDM_INTERCOM_ROOT/hop-b/relay-one.md"

# The reason the envelope stores a REFERENCE and not a path: picking a letter up
# moves it, and a stored path would quietly start lying.
( cd "$TMP/hop-b" && bash "$IC" pickup relay-one >/dev/null 2>&1 )
out="$( cd "$TMP/hop-c" && bash "$IC" chain relay-two 2>&1 )"
says "an archived link still resolves — _done/ is searched too" "$out" "hop-b/_done/relay-one.md"

( cd "$TMP/hop-c" && bash "$IC" send hop-a relay-three --title "What C adds" --reply-to relay-two >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && bash "$IC" chain relay-three 2>&1 )"
says "three hops: the chain reaches the second link" "$out" "hop-c/relay-two"
says "three hops: …and the first" "$out" "hop-b/relay-one"
eq "the chain is derived, not stored — each letter names only its predecessor" \
   "$(grep -c '^reply-to:' "$VDM_INTERCOM_ROOT/hop-a/relay-three.md")" "1"

out="$( cd "$TMP/hop-c" && bash "$IC" send hop-a relay-ghost --reply-to no-such-letter 2>&1 )"; rc=$?
eq "a reference that matches nothing refuses" "$rc" "2"
says "…and says what a reference looks like" "$out" "<identity>/<slug>"
[ ! -f "$VDM_INTERCOM_ROOT/hop-a/relay-ghost.md" ] \
  && ok "…and writes no letter: a letter naming one that is not is worse than none" \
  || bad "relay-ghost.md was written despite the bad reference"

cp "$VDM_INTERCOM_ROOT/hop-c/relay-two.md" "$VDM_INTERCOM_ROOT/hop-a/relay-two.md"
out="$( cd "$TMP/hop-c" && bash "$IC" send hop-a relay-amb --reply-to relay-two 2>&1 )"; rc=$?
eq "an ambiguous bare slug refuses" "$rc" "3"
says "…and names every candidate" "$out" "hop-c/relay-two"
says "…and says how to qualify it" "$out" "--reply-to <identity>/<slug>"
[ ! -f "$VDM_INTERCOM_ROOT/hop-a/relay-amb.md" ] \
  && ok "…and writes no letter" || bad "relay-amb.md was written despite ambiguity"

out="$( cd "$TMP/hop-c" && bash "$IC" send hop-a relay-qual --reply-to hop-c/relay-two 2>&1 )"; rc=$?
eq "the qualified form resolves what the bare one could not" "$rc" "0"
eq "…and records exactly what was asked for" \
   "$(grep '^reply-to:' "$VDM_INTERCOM_ROOT/hop-a/relay-qual.md")" "reply-to: hop-c/relay-two"
rm -f "$VDM_INTERCOM_ROOT/hop-a/relay-two.md"

# A link that is deleted after the fact must be REPORTED, not silently skipped:
# a chain that stops early looks exactly like a chain that was complete.
mv "$VDM_INTERCOM_ROOT/hop-b/_done/relay-one.md" "$TMP/relay-one.parked"
out="$( cd "$TMP/hop-a" && bash "$IC" chain relay-three 2>&1 )"
says "a missing link is named, not skipped" "$out" "(missing"
says "…and the reference that could not be resolved is shown" "$out" "hop-b/relay-one"
mv "$TMP/relay-one.parked" "$VDM_INTERCOM_ROOT/hop-b/_done/relay-one.md"

out="$( cd "$TMP/hop-a" && bash "$IC" chain relay-one 2>&1 )"
says "a letter that starts a chain says so" "$out" "starts the chain"

out="$( cd "$TMP/hop-a" && bash "$IC" chain no-such-letter 2>&1 )"; rc=$?
eq "chain on an unknown slug refuses" "$rc" "2"

echo ""
echo "== body from a file: what was sent is byte-for-byte what was kept =="
# Field request (executor, 2026-09-24): a sender keeps a copy of
# every outgoing letter in its repo, and its owner audits conclusions against
# that copy. With no way to hand `send` a body, the copy was spliced in by a
# script that had to know where the template's placeholder begins and ends —
# two manual steps, and an error in either is a divergence nobody sees, because
# the recipient never reads the copy and the sender never rereads the letter.

# Characters that a substitution pass would eat, and tokens the template uses.
printf '## What we need\n\n- keep `&`, `\\` and `$HOME` as written\n- {{TITLE}} and {{SLUG}} stay literal\n\nLast line, no newline at the end' > "$B/plain.md"

out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-plain --title "From a file" --body "$B/plain.md" 2>&1 )"; rc=$?
eq "--body sends" "$rc" "0"
L="$VDM_INTERCOM_ROOT/hop-b/body-plain.md"
if tail -c "$(wc -c < "$B/plain.md")" "$L" | cmp -s - "$B/plain.md"; then
  ok "the letter ends with the file's bytes, exactly — no newline added, nothing substituted"
else
  bad "the letter ends with the file's bytes, exactly" "$(tail -c 200 "$L")"
fi
says_not "no placeholder is left behind" "$(cat "$L")" "Write the brief below"
eq "the envelope is still the template's" "$(sed -n '2p' "$L")" "intercom: v1"
says "the title is still the letter's heading" "$(cat "$L")" "# From a file"
says "the sender is told the body was checked" "$out" "identical"
says_not "…and is not told to go and write it" "$out" "now write the brief body"

( cd "$TMP/hop-a" && bash "$IC" send hop-b body-eq --body="$B/plain.md" >/dev/null 2>&1 )
[ -f "$VDM_INTERCOM_ROOT/hop-b/body-eq.md" ] && ok "--body=<file> works too" || bad "--body=<file> sent nothing"

out="$( cd "$TMP/hop-c" && bash "$IC" send hop-a body-reply --reply-to hop-c/relay-two --body "$B/plain.md" 2>&1 )"; rc=$?
eq "--body works together with --reply-to" "$rc" "0"
eq "…the reference is in the envelope" \
   "$(grep '^reply-to:' "$VDM_INTERCOM_ROOT/hop-a/body-reply.md")" "reply-to: hop-c/relay-two"
if tail -c "$(wc -c < "$B/plain.md")" "$VDM_INTERCOM_ROOT/hop-a/body-reply.md" | cmp -s - "$B/plain.md"; then
  ok "…and the body is the file"
else
  bad "…and the body is the file"
fi

# A body that opens with its own heading gets no second one from the template.
# Measured 2026-09-30: 142 of the 344 letters sent since --body appeared carried
# two headings in a row — a sender's kept copy starts with `# …`, and the
# template put `# {{TITLE}}` above it, identical or not.
printf '# Own heading\n\nThe text.\n' > "$B/h1.md"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-h1 --title "Another title" --body "$B/h1.md" 2>&1 )"; rc=$?
eq "a body with its own heading sends" "$rc" "0"
L="$VDM_INTERCOM_ROOT/hop-b/body-h1.md"
eq "…and the letter has one heading, the body's" "$(grep '^# ' "$L" 2>/dev/null)" "# Own heading"
if tail -c "$(wc -c < "$B/h1.md")" "$L" | cmp -s - "$B/h1.md"; then
  ok "…the body is still the file, byte for byte"
else
  bad "…the body is still the file, byte for byte" "$(tail -c 120 "$L")"
fi
eq "…one blank line after the banner, then the body — not the template's blank line too" \
   "$(awk '/\*\*Action:\*\*/ { a = NR } a && NR == a + 1 { print ($0 == "" ? "blank" : $0) } a && NR == a + 2 { print; exit }' "$L" | paste -sd '|' -)" "blank|# Own heading"
says "…and the sender is told the --title gave way to the body's heading" "$out" "Own heading"
out="$( cd "$TMP/hop-b" && bash "$IC" check 2>&1 )"
says "check lists the letter under the body's heading" "$out" "• Own heading"
printf '\n\n# Same title\n\nText.\n' > "$B/h1same.md"   # leading blank lines: the heading is the first non-blank line
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-h1same --title "Same title" --body "$B/h1same.md" 2>&1 )"
eq "a body heading equal to the title — still one heading" "$(grep -c '^# ' "$VDM_INTERCOM_ROOT/hop-b/body-h1same.md")" "1"
says_not "…and nothing to report about it" "$out" "heading:"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-h1bare --body "$B/h1.md" 2>&1 )"
says_not "without --title there is no title to have given way — nothing to report" "$out" "heading:"

# Every refusal must leave NO letter: a letter with a placeholder for a body
# looks sent, and that is the failure the request exists to remove.
refuses() {  # refuses <desc> <slug> <expect-in-output> <send args…>
  local desc="$1" slug="$2" want="$3"; shift 3
  local o r
  o="$( cd "$TMP/hop-a" && bash "$IC" send hop-b "$slug" "$@" 2>&1 )"; r=$?
  if [ "$r" -ne 0 ] && [ ! -e "$VDM_INTERCOM_ROOT/hop-b/$slug.md" ]; then
    ok "$desc — refused, no letter written"
  else
    bad "$desc — refused, no letter written" "rc=$r, letter exists: $([ -e "$VDM_INTERCOM_ROOT/hop-b/$slug.md" ] && echo yes || echo no)"
  fi
  says "$desc — says why" "$o" "$want"
}
: > "$B/empty.md"
printf '  \n\n\t\n' > "$B/blank.md"
printf '# Draft\n\n<!-- Write the brief below. Replace this comment -->\n' > "$B/unfilled.md"
refuses "a missing file"                  body-missing  "cannot read"  --body "$B/nope.md"
refuses "an empty file"                   body-empty    "empty"        --body "$B/empty.md"
refuses "a whitespace-only file"          body-blank    "empty"        --body "$B/blank.md"
refuses "a file still holding the placeholder" body-unfilled "placeholder" --body "$B/unfilled.md"
refuses "--body with no path"             body-nopath   "--body"       --body
refuses "a directory"                     body-dir      "cannot read"  --body "$B"

# `--body /dev/stdin` (executor, 2026-10-04): a letter landed with its
# envelope and heading and no body. The emptiness check read the stream, the
# splice read it again — and on macOS a second open of /dev/stdin shares the
# offset with the first, so it read nothing; the after-write comparison then
# compared nothing with nothing. A pipe was refused instead ("cannot read"):
# two ways of handing over the same text, two different failures.
body_tail() { tail -c "$(printf '%s' "$2" | wc -c)" "$VDM_INTERCOM_ROOT/hop-b/$1.md" 2>/dev/null; }
( cd "$TMP/hop-a" && bash "$IC" send hop-b body-heredoc --body /dev/stdin >/dev/null 2>&1 <<'EOF'
Body from a heredoc.
EOF
)
eq "RED: --body /dev/stdin from a heredoc carries the body" "$(body_tail body-heredoc 'Body from a heredoc.
')" "Body from a heredoc."
( cd "$TMP/hop-a" && printf 'Body from a pipe.\n' | bash "$IC" send hop-b body-pipe --body /dev/stdin >/dev/null 2>&1 )
eq "RED: --body /dev/stdin from a pipe carries the body" "$(body_tail body-pipe 'Body from a pipe.
')" "Body from a pipe."
( cd "$TMP/hop-a" && bash "$IC" send hop-b body-procsub --body <(printf 'Body from a process.\n') >/dev/null 2>&1 )
eq "RED: --body <(…) carries the body" "$(body_tail body-procsub 'Body from a process.
')" "Body from a process."
out="$( cd "$TMP/hop-a" && printf 'Said once.\n' | bash "$IC" send hop-b body-label --body /dev/stdin 2>&1 )"
says "…and the report names what the sender gave, not a temporary copy" "$out" "body: /dev/stdin — 11 bytes"
# The body's own status once overwrote the recipient's resolution (2.45.1): a
# plain body to a registered agent was announced as first contact, and a real
# first contact whose body was an outgoing text was not.
says_not "RED: a body to a registered agent is not announced as first contact" "$out" "first contact"
out="$( cd "$TMP/hop-a" && printf 'Hello.\n' | bash "$IC" send body-newcomer hi --first-contact --body /dev/stdin 2>&1 )"
says "…a real first contact with a body still is" "$out" "first contact"
printf -- '---\nchannel: intercom\n---\n\n> Notes to self.\n\n---\n\nHello.\n' > "$TMP/fc-comms.md"
out="$( cd "$TMP/hop-a" && bash "$IC" send body-newcomer2 hi --first-contact --body "$TMP/fc-comms.md" 2>&1 )"
says "RED: …and so is one whose body is an outgoing text" "$out" "first contact"
o="$( cd "$TMP/hop-a" && : | bash "$IC" send hop-b body-stdin-empty --body /dev/stdin 2>&1 )"; r=$?
if [ "$r" -ne 0 ] && [ ! -e "$VDM_INTERCOM_ROOT/hop-b/body-stdin-empty.md" ]; then ok "RED: an empty stdin is refused, no letter written"
else bad "RED: an empty stdin is refused, no letter written" "rc=$r"; fi
says "…says why" "$o" "empty"

# A relative path is the sender's, read from where the sender stands.
mkdir -p "$TMP/hop-a/docs/comms"
cp "$B/plain.md" "$TMP/hop-a/docs/comms/out.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b body-rel --body docs/comms/out.md >/dev/null 2>&1 )
if [ -f "$VDM_INTERCOM_ROOT/hop-b/body-rel.md" ] && \
   tail -c "$(wc -c < "$B/plain.md")" "$VDM_INTERCOM_ROOT/hop-b/body-rel.md" | cmp -s - "$B/plain.md"; then
  ok "a relative --body path is read from the sender's directory"
else
  bad "a relative --body path is read from the sender's directory"
fi
ls -a "$VDM_INTERCOM_ROOT/hop-b" | grep -q '\.render\.' \
  && bad "no half-rendered file is left in the inbox" "$(ls -a "$VDM_INTERCOM_ROOT/hop-b")" \
  || ok "no half-rendered file is left in the inbox"

# An outgoing text kept the vdm-comms way: frontmatter with `channel:`, a
# service header for the sender, a `---` line, then the letter. Field case (HQ,
# 2026-10-07): a brief sent from such a file arrived with its frontmatter and
# its notes-to-self on top. What goes is the text below the line.
printf -- '---\nchannel: intercom\nsent: false\n---\n\n# → hop-b (intercom)\n\n> Notes to self: what we know, what stays out.\n\n---\n\n# The brief itself\n\nThe text to send.\n' > "$B/comms.md"
printf '\n# The brief itself\n\nThe text to send.\n' > "$B/comms-below.md"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-comms --body "$B/comms.md" 2>&1 )"; rc=$?
eq "RED: an outgoing text with channel: sends" "$rc" "0"
L="$VDM_INTERCOM_ROOT/hop-b/body-comms.md"
says_not "RED: …without its service header" "$(cat "$L")" "Notes to self"
says_not "…and without its own frontmatter" "$(cat "$L")" "channel: intercom"
if tail -c "$(wc -c < "$B/comms-below.md")" "$L" | cmp -s - "$B/comms-below.md"; then
  ok "…the body is the text below the line, byte for byte"
else
  bad "…the body is the text below the line, byte for byte" "$(tail -c 160 "$L")"
fi
eq "…its heading is the letter's" "$(grep '^# ' "$L" 2>/dev/null)" "# The brief itself"
says "…and the sender is told which part went" "$out" "below its \`---\` line"
printf -- '---\nchannel: intercom\n---\n\n# → hop-b\n\n> Notes to self.\n\nThe text.\n' > "$B/comms-noline.md"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-noline --body "$B/comms-noline.md" 2>&1 )"; rc=$?
eq "RED: channel: without a --- line below the header is refused" "$rc" "2"
[ -f "$VDM_INTERCOM_ROOT/hop-b/body-noline.md" ] && bad "…and nothing is written" || ok "…and nothing is written"
says "…saying what is missing" "$out" "no \`---\` line"
printf -- '---\ntitle: kept copy\n---\n\nBody of a kept copy.\n' > "$B/fm-nochannel.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b body-fm --body "$B/fm-nochannel.md" >/dev/null 2>&1 )
if tail -c "$(wc -c < "$B/fm-nochannel.md")" "$VDM_INTERCOM_ROOT/hop-b/body-fm.md" | cmp -s - "$B/fm-nochannel.md"; then
  ok "a file whose frontmatter declares no channel is still sent byte for byte"
else
  bad "a file whose frontmatter declares no channel is still sent byte for byte"
fi

echo ""
echo "== a value flag at the end of the line refuses instead of hanging =="
# `--x) v="${2:-}"; shift 2` with the flag as the last argument shifts nothing,
# and the loop sees the same flag forever. Found 2026-09-24 while adding --body:
# `send <to> <slug> --title` hung until killed. Each call runs under an alarm;
# exit 142 is the alarm, i.e. the hang.
bounded() { perl -e 'alarm 10; exec @ARGV' "$@"; }
for flag in --title --from-agent --reply-to --to --body; do
  out="$( cd "$TMP/hop-a" && bounded bash "$IC" send hop-b dangling "$flag" 2>&1 )"; rc=$?
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 142 ]; then ok "send … $flag (no value) refuses"; else bad "send … $flag (no value) refuses" "rc=$rc"; fi
  says "…and names $flag" "$out" "$flag needs a value"
done
[ ! -e "$VDM_INTERCOM_ROOT/hop-b/dangling.md" ] && ok "…and none of them wrote a letter" || bad "a dangling flag wrote a letter"
out="$( cd "$TMP/hop-a" && bounded bash "$IC" register --name 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ] && [ "$rc" -ne 142 ]; then ok "register --name (no value) refuses"; else bad "register --name (no value) refuses" "rc=$rc"; fi
out="$( cd "$TMP/hop-a" && bounded bash "$IC" names add --for 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ] && [ "$rc" -ne 142 ]; then ok "names add --for (no value) refuses"; else bad "names add --for (no value) refuses" "rc=$rc"; fi
out="$( cd "$TMP/hop-a" && bounded bash "$IC" describe --for 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ] && [ "$rc" -ne 142 ]; then ok "describe --for (no value) refuses"; else bad "describe --for (no value) refuses" "rc=$rc"; fi

echo ""
echo "== a command that writes refuses what it does not understand =="
# `send` learned this from `--reply-too`; the other writers still shifted past
# anything unknown. The case that made it urgent (product, 2026-09-29): a brief
# proposed `pickup <slug> --done "…"`, and on a version without that flag the
# call archives the brief and drops the outcome — success-shaped silence.
( cd "$TMP/hop-a" && bash "$IC" send hop-b strict-one --body "$B/plain.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup strict-one --done "shipped" 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ]; then ok "pickup with an unknown flag refuses"; else bad "pickup with an unknown flag refuses" "rc=$rc"; fi
says "…and names the flag" "$out" "--done"
[ -f "$VDM_INTERCOM_ROOT/hop-b/strict-one.md" ] && ok "…and archives nothing" || bad "pickup archived despite the unknown flag"
out="$( cd "$TMP/hop-b" && bash "$IC" pickup strict-one stray 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ] && [ -f "$VDM_INTERCOM_ROOT/hop-b/strict-one.md" ]; then ok "pickup with a stray argument refuses and archives nothing"; else bad "pickup with a stray argument refuses and archives nothing" "rc=$rc"; fi
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b strict-two "A title without --title" 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ] && [ ! -e "$VDM_INTERCOM_ROOT/hop-b/strict-two.md" ]; then ok "send with a stray argument refuses and writes no letter"; else bad "send with a stray argument refuses and writes no letter" "rc=$rc"; fi
says "…and names the argument" "$out" "A title without --title"
before="$(cat "$VDM_INTERCOM_ROOT/_registry/hop-a.json")"
out="$( cd "$TMP/hop-a" && bash "$IC" register --nmae "typo name" 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ]; then ok "register with an unknown flag refuses"; else bad "register with an unknown flag refuses" "rc=$rc"; fi
says "…and names the flag" "$out" "--nmae"
eq "…and leaves the registry as it was" "$(cat "$VDM_INTERCOM_ROOT/_registry/hop-a.json")" "$before"
out="$( cd "$TMP/hop-a" && bash "$IC" claim some-inbox --forse 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ]; then ok "claim with an unknown flag refuses"; else bad "claim with an unknown flag refuses" "rc=$rc"; fi
says "…and names the flag, not some other reason" "$out" "--forse"

# The sections below answer briefs, and an answer names whom to wake.
ic_sessions
R="$VDM_INTERCOM_ROOT"
printf 'Please ship X.\n' > "$B/ask.md"

echo "== one slug, one letter: an inbox and its archive never share a name =="
# Field case (echelon, 2026-10-06): one sender wrote the same slug twice, a day
# apart. The first letter lay in _done/, the second in the inbox, and
# `<identity>/<slug>` named both — so `reply` was refused as ambiguous, and the
# advice "qualify it as <identity>/<slug>" repeated the very reference that was
# ambiguous. `send` checked the inbox for a clash, never the archive.
( cd "$TMP/hop-a" && bash "$IC" send hop-b dup-one --title "First" --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" pickup dup-one >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b dup-one --title "Second" --body "$B/ask.md" 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && ok "RED: send refuses a slug the recipient's archive already holds" \
  || bad "RED: send refuses a slug the recipient's archive already holds" "rc=$rc"
[ ! -f "$R/hop-b/dup-one.md" ] && ok "…and writes nothing" || bad "…and writes nothing" "a second dup-one is in the inbox"
says "…names the archived letter" "$out" '"First"'
says "…offers a free slug" "$out" "dup-one-2"
says "…and the link, in case this letter continues that one" "$out" "--reply-to hop-b/dup-one"

# A clash already on disk — left by an older version, or a sender on another
# machine that has not updated yet. The reply must still go out, linked to the
# letter it answers and not to its older namesake.
( cd "$TMP/hop-a" && bash "$IC" send hop-b dup-two --title "Old ask" --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" pickup dup-two >/dev/null 2>&1 )
sed -e 's/^# Old ask$/# New ask/' -e 's/^status: done$/status: pending/' \
  "$R/hop-b/_done/dup-two.md" > "$R/hop-b/dup-two.md"
out="$( cd "$TMP/hop-b" && bash "$IC" reply dup-two --done "Did the new ask" --ball "nobody — closed" 2>&1 )"; rc=$?
eq "RED: reply to a letter whose slug its archive also holds goes out" "$rc" "0"
L2="$(ls "$R/hop-a"/dup-two-outcome*.md 2>/dev/null | head -1)"
rt="$(grep '^reply-to:' "$L2" 2>/dev/null | sed 's/^reply-to: //')"
case "$rt" in
  hop-b/dup-two.[0-9]*) ok "…linked to the answered letter under a name of its own" ;;
  *)                    bad "…linked to the answered letter under a name of its own" "reply-to: ${rt:-none}" ;;
esac
says "…a name that leads to the new letter, not its namesake" \
  "$(cd "$TMP/hop-a" && bash "$IC" chain "${rt:-none}" 2>&1)" "New ask"
[ ! -f "$R/hop-b/dup-two.md" ] && ok "…and the answered letter is archived" || bad "…and the answered letter is archived"
says "…the older namesake is left as it was" "$(cat "$R/hop-b/_done/dup-two.md" 2>/dev/null)" "# Old ask"
# Here the brief is archived and announced BEFORE the outcome goes out, so a
# reader that stops early would leave it archived with no answer at all.
for m in dfl ign; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "dup-cut-$m" --title "Old cut" --body "$B/ask.md" >/dev/null 2>&1 )
  ( cd "$TMP/hop-b" && bash "$IC" pickup "dup-cut-$m" >/dev/null 2>&1 )
  sed -e 's/^status: done$/status: pending/' "$R/hop-b/_done/dup-cut-$m.md" > "$R/hop-b/dup-cut-$m.md"
  ( cd "$TMP/hop-b" && cut_short "$m" bash "$IC" reply "dup-cut-$m" --done "x" --ball "nobody — closed" )
  [ -n "$(ls "$R/hop-a"/dup-cut-$m-outcome*.md 2>/dev/null)" ] \
    && ok "RED: …and with the output cut short, the outcome still goes out ($m)" \
    || bad "RED: …and with the output cut short, the outcome still goes out ($m)" "$(ls "$R/hop-a" | tr '\n' ' ')"
done
# A relay that names such a clash cannot be qualified out of it — the advice
# must say what does tell the two apart.
sed -e 's/^status: done$/status: pending/' "$R/hop-b/_done/dup-two.md" > "$R/hop-b/dup-three.md"
cp "$R/hop-b/dup-three.md" "$R/hop-b/_done/dup-three.md"
out="$( cd "$TMP/hop-c" && bash "$IC" send hop-a relay-clash --reply-to hop-b/dup-three --body "$B/ask.md" 2>&1 )"; rc=$?
eq "a relay naming a clash is refused" "$rc" "3"
says "…with what tells the two apart" "$out" "gets a name of its own"
says_not "…not the qualifying advice that cannot work" "$out" "Qualify it"

echo "== one brief to several agents: every answer has a name of its own =="
# Field case (reported 2026-10-13): echelon sent one brief to two agents; both
# answered from two machines 46 s apart, both answers were `<slug>-outcome`, and
# Syncthing turned the second into a conflict copy. reply's "is the name free?"
# sees one machine only, so the name itself must differ.
( cd "$TMP/hop-a" && bash "$IC" send hop-b bcast --title "To both" --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-a" && bash "$IC" send hop-c bcast --title "To both" --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" reply bcast --done "b did it" --ball "nobody — closed" >/dev/null 2>&1 )
( cd "$TMP/hop-c" && bash "$IC" reply bcast --done "c did it" --ball "nobody — closed" >/dev/null 2>&1 )
[ -f "$R/hop-a/bcast-outcome-hop-b.md" ] && [ -f "$R/hop-a/bcast-outcome-hop-c.md" ] \
  && ok "RED: each answer to a brief sent to several agents carries its answerer's identity" \
  || bad "RED: each answer to a brief sent to several agents carries its answerer's identity" "$(ls "$R/hop-a")"
[ ! -e "$R/hop-a/bcast-outcome.md" ] && ok "…so no answer can take the bare name on another machine" \
  || bad "…so no answer can take the bare name on another machine"
eq "…and still chains to the brief" "$(grep '^reply-to:' "$R/hop-a/bcast-outcome-hop-c.md" 2>/dev/null)" "reply-to: hop-c/bcast"
( cd "$TMP/hop-a" && bash "$IC" send hop-b solo --title "To one" --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" reply solo --done "done" --ball "nobody — closed" >/dev/null 2>&1 )
[ -f "$R/hop-a/solo-outcome.md" ] && ok "a brief to one agent keeps the plain name" \
  || bad "a brief to one agent keeps the plain name" "$(ls "$R/hop-a")"

# What is already on disk: Syncthing's copy of the second letter, with the first
# letter's envelope. check lists it; pickup must reach it by its own name.
C="$R/hop-b/clash.sync-conflict-20261009-114036-abcdefg.md"
printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-b\nslug: clash\nstatus: pending\n---\n\n# The second\n' > "$C"
out="$( cd "$TMP/hop-b" && bash "$IC" check 2>&1 )"
says "RED: check offers the copy's pickup by its file name" "$out" "pickup clash.sync-conflict-20261009-114036-abcdefg"
says "…and says what the copy is" "$out" "a second letter that got the name \`clash\` on another machine"
( cd "$TMP/hop-b" && bash "$IC" pickup clash.sync-conflict-20261009-114036-abcdefg >/dev/null 2>&1 ); rc=$?
[ "$rc" -eq 0 ] && [ ! -e "$C" ] && ok "…and that pickup archives it" || bad "…and that pickup archives it" "rc=$rc"

ic_done
