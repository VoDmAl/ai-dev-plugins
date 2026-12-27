#!/bin/bash
# intercom-transcript.test.sh — what intercom reads of a session transcript: the same answer
# as the grep pipelines gave, from the end of the file the answer lies at.
#
# The finding (docs/tasks/intercom-transcript-reads). `check` read every transcript of the
# project's last hours from its first byte to its last for one line near its end, and grep
# of macOS takes about 10 s of processor time on a gigabyte: on a project with a transcript
# of that size `check` ran past two minutes.
#
# SAME    every function answers as its grep pipeline does, on each shape of a transcript:
#         no start line, one, many; the line quoted in a conversation; the old wordings; a
#         line longer than a block, on the edge of one, last with no newline, cut short;
#         an empty file, and none. The pipelines are in the code still: they are the way
#         where there is no perl, and here the second opinion.
# KNOWN   what the answer must be, said by hand, so two equal wrong answers do not pass.
# GROWS   a transcript written to while it is read.
# READS   how many bytes and how many passes, counted, never seconds: under load those lie.
#
# Run: bash tests/intercom-transcript.test.sh   (exit 0 = all pass)
# On another copy of the plugin: INTERCOM_COMMON=<…/scripts/intercom-common.sh>
set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID CLAUDE_PROJECT_DIR TMUX TMUX_PANE \
      PERL5OPT PERL5LIB PERL_UNICODE 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON="${INTERCOM_COMMON:-$ROOT/plugins/vdm/scripts/intercom-common.sh}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
most() { if [ "$2" -le "$3" ]; then ok "$1: $2 ≤ $3"; else bad "$1" "$2 is over $3"; fi; }

for t in perl python3 jq; do
  command -v "$t" >/dev/null 2>&1 || { printf 'intercom-transcript tests need %s — skipping (0 assertions).\n' "$t"; exit 0; }
done

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t ictrans)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"

# A perl that fails: the functions then take their grep pipelines.
NOPERL="$TMP/noperl"; mkdir -p "$NOPERL"
printf '#!/bin/sh\nexit 127\n' > "$NOPERL/perl"; chmod +x "$NOPERL/perl"

# answers <transcript> — every function's answer, one a line, the unit separator as |.
# answers <transcript>… into <dir> — the same of many, a file each, from one shell.
cat > "$TMP/answers.sh" <<'SH'
. "$1" 2>/dev/null; into="$2"; shift 2
for f in "$@"; do
  {
    printf 'machine=%s\n' "$(_intercom_transcript_machine "$f")"
    printf 'by=%s\n'      "$(_intercom_transcript_by "$f")"
    printf 'host=%s\n'    "$(_intercom_transcript_vdx_host "$f")"
    printf 'topic=%s\n'   "$(_intercom_transcript_topic "$f")"
    printf 'typed=%s\n'   "$(_intercom_last_typed "$f")"
    printf 'hq=%s\n'      "$(_intercom_transcript_hq "$f" && echo yes)"
    printf 'words=%s\n'   "$(_intercom_human_turns "$f" | cut -c1-60 | paste -sd '/' -)"
  } 2>&1 | tr '\037' '|' > "${into:-/dev/stdout}${into:+/$(basename "$f" .jsonl)}"
done
SH
answers() { bash "$TMP/answers.sh" "$COMMON" "" "$1"; }
by_grep() { PATH="$NOPERL:$PATH" answers "$1"; }
field()   { sed -n "s/^$2=//p" <<<"$1"; }

# --- the transcripts ------------------------------------------------------------
T="$TMP/t"; mkdir -p "$T"
python3 - "$T" <<'PYEOF'
import json, os, sys
root = sys.argv[1]
BLOCK = 1 << 16            # the first block transcript-lines.pl reads
def dump(r): return json.dumps(r, ensure_ascii=False, separators=(",", ":"))
def start(machine, host=None, by=None, mode="", head="🪪 You are", pad=0, last=None):
    text = "[intercom] %s `demo` on `%s`" % (head, machine)
    if host: text += " (vdx `%s`)" % host
    if by: text += ", started by an agent (`@vdx_by` %s)" % by
    text += {"": ".", "focused": ". 🔇 Focused session on «%s»: mail is not shown here." % (last or "a topic"),
             "mail": ". 📮 Intercom session: read the inbox.", "oldmail": ". 📮 Mail session: read the inbox."}[mode]
    return dump({"attachment": {"type": "hook_success", "hookEvent": "SessionStart", "content": text + "я" * pad},
                 "type": "attachment", "cwd": "/home/u/demo"})
def human(text, at, **kw):
    return dump(dict({"type": "user", "timestamp": "2026-12-20T10:%02d:00.500Z" % at, "turnOrigin": "human",
                      "message": {"content": text}}, **kw))
def queued(text, at, kind="human", mode="prompt"):
    return dump({"type": "attachment", "timestamp": "2026-12-20T10:%02d:00Z" % at, "attachment": {
        "type": "queued_command", "commandMode": mode, "origin": {"kind": kind}, "prompt": text}})
def topic(text):
    return dump({"type": "attachment", "attachment": {"type": "hook_additional_context", "hookEvent": "UserPromptSubmit",
                 "content": ["vdx ai: the topic of this focused session is «%s»\n· more" % text]}})
def said(text, kind="hook_success", event="SessionStart"):
    return dump({"type": "attachment", "attachment": {"type": kind, "hookEvent": event, "content": text}})
VDXHQ = "vdx ai: this machine is `m1`\n· this is the project's HQ session (`vdx ai --hq`): what comes from outside"
def fill(n, ch="x"):
    return dump({"type": "assistant", "timestamp": "2026-12-20T09:00:00Z", "message": {"content": ch * n}})
def put(name, *lines, end="\n"):
    with open(os.path.join(root, name + ".jsonl"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + end)

CMD = "<command-name>/vdm:intercom</command-name>"
put("empty", end="")
put("no-start", fill(300), human("hello", 1), fill(300))
put("one", fill(10), start("m1", "h1", "agent"), human("LAUNCH", 1), human("mine", 2), fill(200000))
put("launch-only", start("m1", "h1", "hq"), human("LAUNCH", 1), fill(200000))
put("many", start("m1", "h1", "hq"), human("LAUNCH", 1), fill(100000), start("m2", "h2"), human("b", 5), fill(100000),
    start("m3", "h3", mode="focused", last="the last"), topic("asked first"), human("c", 7), fill(100000), topic("asked last"), fill(9))
put("last-has-no-host", start("m1", "h1"), fill(70000), start("m2"), fill(70000))
quoted = start("quoted", "hq9", "letter", "mail")
put("quoted", start("m1", "h1"), human("look: " + quoted, 3), fill(50), dump({"type": "user", "message": {"content": [
    {"type": "tool_result", "content": quoted + topic("quoted topic")}]}}), fill(70000))
put("quoted-only", fill(10), human("look: " + quoted, 3), fill(70000))
put("old-mail", start("m1", mode="oldmail"), human(CMD, 1), human("joined", 4), fill(70000))
put("mail-launch-only", start("m1", mode="mail"), human(CMD, 1), fill(70000))
put("mail-command-typed-later", start("m1"), human("hi", 1), human(CMD, 4), fill(70000))
put("old-incomplete", start("m1", head="INCOMPLETE for"), fill(70000), start("m2", "h2", head="INCOMPLETE for"), fill(9))
put("longer-than-a-block", start("m1", "h1"), fill(10), start("m2", "h2", pad=3 * BLOCK), fill(10))
put("long-lines-around", start("m1", "h1"), fill(9 * BLOCK), human("a", 1), fill(20 * BLOCK, "я"), human("b", 2), fill(30 * BLOCK))
put("no-newline-at-end", fill(70000), start("m1", "h1"), end="")
put("only-line-no-newline", start("m1", "h1", "agent"), end="")
whole = start("m2", "h2", "agent")
put("cut-short", start("m1", "h1"), human("a", 1), fill(100), whole[:len(whole) - 40], end="")
put("cut-in-the-key", start("m1", "h1"), human("a", 1), fill(100), whole[:40], end="")
put("cut-turn", start("m1"), human("a", 1), human("b", 2)[:60], end="")
put("other-hook-last", start("m1", "h1"), dump({"attachment": {"type": "hook_success", "hookEvent": "SessionStart",
    "content": "[crystal] active"}, "type": "attachment"}), fill(10))
put("other-record-last", start("m1", "h1"), start("m9", "h9", "hq", "mail").replace("hook_success", "hook_additional_context"), fill(10))
put("queued", start("m1"), human("a", 1), queued("mid", 6), queued("PEER", 7, "peer"), queued("TASK", 8, "human", "task-notification"))
put("summary-last", start("m1", by="agent"), human("LAUNCH", 1), human("SUMMARY", 9, isCompactSummary=True), human("m", 10, isMeta=True),
    human("s", 11, isSidechain=True), fill(70000))
put("hq-by-vdx", start("m1"), said(VDXHQ, "hook_additional_context"), human("a", 1), fill(200000))
put("hq-by-vdm", start("m1"), said("🧷 This HQ session may break off at any moment"), fill(70000))
put("hq-quoted", start("m1"), human("look: " + said(VDXHQ), 3), said(VDXHQ, event="UserPromptSubmit"), fill(70000))
put("no-time", start("m1"), dump({"type": "user", "turnOrigin": "human", "message": {"content": "x"}}))
# The start line at every offset round the edge of the first block, from either end.
for d in range(-3, 4):
    s = start("m2", "h2", "agent"); n = len(s.encode()) + 1
    base = len(fill(0).encode()) + 1
    put("edge-end-begins%+d" % d, start("m1", "h1"), fill(5), s, fill(BLOCK - n - base + d))
    put("edge-end-ends%+d" % d, start("m1", "h1"), fill(5), s, fill(BLOCK - base + d))
    put("edge-top-begins%+d" % d, fill(BLOCK - base + d), s, fill(5), start("m3", "h3"))
    put("edge-top-ends%+d" % d, fill(BLOCK - n - base + d), s, fill(5), start("m3", "h3"))
# …and with the edge inside it, so that neither piece holds the whole rule.
s = start("m2", "h2", "agent"); n = len(s.encode()) + 1
for k in range(5, n, 23):
    put("cut-from-end-%d" % k, start("m1", "h1"), fill(5), s, fill(BLOCK - base - (n - k)))
    put("cut-from-top-%d" % k, fill(BLOCK - base - k), s, fill(5), start("m3", "h3"))
PYEOF
printf '\n\n\n' > "$T/newlines.jsonl"

echo "== SAME: the answer of the grep pipelines, on every shape =="
R="$TMP/read"; W="$TMP/whole-way"; mkdir -p "$R" "$W"
bash "$TMP/answers.sh" "$COMMON" "$R" "$T"/[a-l]*.jsonl & bash "$TMP/answers.sh" "$COMMON" "$R" "$T"/[!a-l]*.jsonl "$T/none.jsonl" &
PATH="$NOPERL:$PATH" bash "$TMP/answers.sh" "$COMMON" "$W" "$T"/*.jsonl "$T/none.jsonl" & wait
n=0
for g in "$W"/*; do
  n=$((n+1)); f="$R/$(basename "$g")"
  if cmp -s "$f" "$g"; then PASS=$((PASS+1)); else bad "$(basename "$g")" "read: $(tr '\n' ' ' < "$f")— grep: $(tr '\n' ' ' < "$g")"; fi
done
eq "every transcript compared, and the one that is not there" "$n" "$(($(ls "$T"/*.jsonl | wc -l) + 1))"
eq "…each with seven answers" "$(cat "$R"/* | grep -c '^[a-z]*=')" "$((n * 7))"

echo "== KNOWN: and it is the right one =="
known() { eq "$1: $2" "$(field "$(<"$R/$1")" "$2")" "$3"; }
known empty machine ""
known no-start machine ""
known no-start typed "2026-12-20T10:01:00Z"
known one machine "m1|"
known one by agent
known one typed "2026-12-20T10:02:00Z"
known launch-only typed ""
known many machine "m3|focused"
known many by hq
known many host h3
known many topic "asked last"
known many typed "2026-12-20T10:07:00Z"
known last-has-no-host machine "m2|"
known last-has-no-host host h1
known quoted machine "m1|"
known quoted by ""
known quoted topic ""
known quoted typed "2026-12-20T10:03:00Z"
known quoted-only machine ""
known old-mail machine "m1|mail"
known old-mail typed "2026-12-20T10:04:00Z"
known mail-launch-only typed ""
known mail-command-typed-later typed "2026-12-20T10:04:00Z"
known old-incomplete machine "m2|"
known longer-than-a-block machine "m2|"
known longer-than-a-block host h2
known long-lines-around machine "m1|"
known long-lines-around typed "2026-12-20T10:02:00Z"
known no-newline-at-end host h1
known only-line-no-newline by agent
known cut-short machine "m2|"
known cut-in-the-key machine "m1|"
known other-hook-last machine "m1|"
known other-record-last machine "m1|"
known cut-from-end-51 machine "m2|"
known cut-from-top-51 by agent
known queued typed "2026-12-20T10:06:00Z"
known summary-last typed ""
known hq-by-vdx hq yes
known hq-by-vdm hq yes
known hq-quoted hq ""
known many hq ""
known many words "LAUNCH/b/c"
known queued words "a/mid/"   # the last line is empty: a task the harness queued, no words of anyone
known summary-last words "LAUNCH"
known edge-end-begins+0 machine "m2|"
known edge-end-ends-1 machine "m2|"
known edge-top-begins+0 by agent
known edge-top-ends+1 by agent

echo "== GROWS: written to while it is read =="
# Each answer is a start line that was there: none older than what stood before the call,
# none newer than what stood after it.
G="$TMP/grows.jsonl"; : > "$G"
python3 - "$G" "$TMP/stop" <<'PYEOF' &
import json, os, sys, time
path, stop = sys.argv[1:]
with open(path, "a", encoding="utf-8") as fh:
    for i in range(1, 20000):
        fh.write(json.dumps({"type": "assistant", "message": {"content": "x" * 30000}}) + "\n")
        line = json.dumps({"attachment": {"type": "hook_success", "hookEvent": "SessionStart",
                           "content": "[intercom] 🪪 You are `demo` on `m%d` (vdx `h%d`)." % (i, i)}}, ensure_ascii=False, separators=(",", ":"))
        fh.write(line[:50]); fh.flush(); fh.write(line[50:] + "\n"); fh.flush()
        if os.path.exists(stop): break
        time.sleep(0.004)
PYEOF
WRITER=$!
cat > "$TMP/grows.sh" <<'SH'
. "$1" 2>/dev/null
last_m() { tail -c 200000 "$G" | grep -o 'on `m[0-9]*' | tail -1 | tr -dc 0-9; }
while [ -z "$(last_m)" ]; do :; done
wrong=0; moved=0
for i in $(seq 1 40); do
  lo="$(last_m)"; a="$(_intercom_transcript_machine "$G")"; hi="$(last_m)"; a="${a#m}"; a="${a%$'\037'}"
  [ -n "$a" ] && [ "$a" -ge "$lo" ] && [ "$a" -le "$hi" ] || wrong=$((wrong+1))
  [ "$hi" = "$lo" ] || moved=$((moved+1))
done
echo "$wrong $moved"
SH
read -r wrong moved <<<"$(G="$G" bash "$TMP/grows.sh" "$COMMON" 2>/dev/null)"
: > "$TMP/stop"; wait "$WRITER" 2>/dev/null
eq "40 calls, each the last start line of its moment" "$wrong" 0
most "…and the file grew during at least ten of them" 10 "$moved"

echo "== READS: how much of it, and by what =="
# 40 MB: start lines at the top, in the middle and 2 MB from the end.
python3 - "$T" "$TMP" <<'PYEOF'
import os, sys
t, tmp = sys.argv[1:]
many = open(os.path.join(t, "many.jsonl"), encoding="utf-8").read().split("\n")
s1, s2, s3 = [l for l in many if '"hookEvent":"SessionStart"' in l]
typed = [l for l in many if '"turnOrigin":"human"' in l]
told = [l for l in many if '"hook_additional_context"' in l][-1]
big = '{"type":"assistant","message":{"content":"%s"}}' % ("x" * 1000000)
with open(os.path.join(tmp, "big.jsonl"), "w", encoding="utf-8") as fh:
    for part in ([s1, typed[0]], [big] * 19, [s2, typed[1]], [big] * 19, [s3, told, typed[2]], [big] * 2):
        fh.write("\n".join(part) + "\n")
PYEOF
BIG="$TMP/big.jsonl"
SHIM="$TMP/shim"; mkdir -p "$SHIM" "$TMP/mod"
cat > "$TMP/mod/ReadCount.pm" <<'PM'
package ReadCount;
my $n = 0;
BEGIN { *CORE::GLOBAL::sysread = sub (*\$$;$) {
  my $r = @_ > 3 ? CORE::sysread($_[0], ${$_[1]}, $_[2], $_[3]) : CORE::sysread($_[0], ${$_[1]}, $_[2]);
  $n += $r || 0; $r } }
END { if (open my $o, '>>', $ENV{READ_BYTES}) { print $o "$n $ARGV[0]\n" } }
1;
PM
# Any other command that is handed the transcript by name reads all of it.
for c in grep awk sed cat tail; do
  printf '#!/bin/bash\nfor a in "$@"; do [ "$a" != "$READ_FILE" ] || echo "%s" >> "$READ_WHOLE"; done\nexec "%s" "$@"\n' "$c" "$(type -P "$c")" > "$SHIM/$c"
  chmod +x "$SHIM/$c"
done
# reads <function> — "<bytes read> <reads> <whole passes>" of one call on the big transcript.
reads() {
  : > "$TMP/bytes"; : > "$TMP/whole"
  READ_BYTES="$TMP/bytes" READ_WHOLE="$TMP/whole" READ_FILE="$BIG" PERL5OPT="-I$TMP/mod -MReadCount" PATH="$SHIM:$PATH" \
    bash -c '. "$1" 2>/dev/null; "$2" "$3"' _ "$COMMON" "$1" "$BIG" >/dev/null 2>&1
  awk -v w="$(grep -c . "$TMP/whole")" '{ b += $1; n++ } END { print b + 0, n + 0, w }' "$TMP/bytes"
}
SIZE=$(wc -c < "$BIG" | tr -d ' ')
most "the fixture is of 40 MB" 40 $((SIZE / 1000000))
for w in "_intercom_transcript_by 1 100000" "_intercom_transcript_machine 1 5000000" "_intercom_transcript_vdx_host 1 5000000" \
         "_intercom_transcript_topic 1 5000000" "_intercom_last_typed 1 45000000" "_intercom_human_turns 1 $SIZE"; do
  set -- $w
  read -r b r p <<<"$(reads "$1")"
  eq "RED: $1 hands it whole to no grep, awk or sed" "$p" 0
  eq "…and opens it once" "$r" "$2"
  most "…bytes read, of $SIZE" "$b" "$3"
done
# Two turns of the owner near the end are enough to answer: the way to the launch is not read.
{ cat "$BIG"; grep -F '"turnOrigin":"human"' "$T/many.jsonl"; } > "$TMP/big2.jsonl"; BIG="$TMP/big2.jsonl"
read -r b r p <<<"$(reads _intercom_last_typed)"
most "_intercom_last_typed with two turns near the end, bytes" "$b" 100000

export PERL_UNICODE=SDA
read -r b r p <<<"$(reads _intercom_transcript_machine)"
unset PERL_UNICODE
eq "RED: an environment that asks perl for UTF-8 by default does not send it to grep" "$p" 0

echo "== without perl =="
a="$(by_grep "$BIG")"
eq "the answer stands" "$(field "$a" machine)" "m3|focused"
eq "a caller that asks perl for UTF-8 by default gets the same" "$(PERL_UNICODE=SDA answers "$T/longer-than-a-block.jsonl")" "$(by_grep "$T/longer-than-a-block.jsonl")"

echo
echo "── intercom-transcript: $PASS passed, $FAIL failed ──"
[ "$FAIL" -eq 0 ]
