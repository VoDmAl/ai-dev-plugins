#!/bin/bash
# broken-pipe.test.sh — a correct result is not printed beside "write error: Broken pipe".
#
# The finding (docs/tasks/printf-pipe-write-error). A reader that stops early — `head -1`,
# `grep -q`, `awk '… exit'` — closes the pipe; a writer that still has something to write
# gets EPIPE, and where SIGPIPE is ignored bash says `printf: write error: Broken pipe`.
# The verdict is right and the command reads as failed: the agent that saw it re-read its
# letter to make sure it had gone. Two shapes print it, and the second was found late:
#
#   a value past the pipe buffer    `printf '%s\n' "$big" | grep -q x` (20 KB silent, 60 KB not)
#   a writer that writes twice      `f | head -1`, where f prints a line at a time: any size,
#                                   by a race — nine sessions of one machine in December 2026
#
# One line, however long, is safe before grep: it reads the line to its end to match it. A
# hook's payload is one line of JSON; GREEN HOOKS below holds that, a multi-line one would not.
#
# RULE    no function of the suite is piped into a reader that stops early (source pass).
#         A value held in a variable is not covered: whether it can be long is a judgement,
#         and the 21 such places left are short (the crystal, DL #2).
# HOOKS   every registered hook, a 300 KB payload, SIGPIPE ignored, with python3 and without.
# PLACES  each place that did print it, on an input that makes it print.
#
# SIGPIPE is checked with perl: `trap -p PIPE` of bash 3.2 is silent about a signal ignored
# by the parent, and two earlier measurements took that silence for "default".
#
# Run: bash tests/broken-pipe.test.sh   (exit 0 = all pass)
# On another copy of the repository: BP_ROOT=<dir> bash tests/broken-pipe.test.sh
set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID CLAUDE_PROJECT_DIR TMUX TMUX_PANE 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

ROOT="${BP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
# quiet <case> <output> — the output holds no broken-pipe line.
quiet() { case "$2" in *"roken pipe"*) bad "$1" "$(grep -m1 'roken pipe' <<<"$2")" ;; *) ok "$1" ;; esac; }
for t in jq python3 perl; do command -v "$t" >/dev/null 2>&1 || { echo "broken-pipe: $t is required" >&2; exit 1; }; done

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t brokenpipe)"; TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "${TMP:?}"' EXIT
# ign <command…> — run it with SIGPIPE ignored, as its parent would leave it.
ign() { bash -c "trap '' PIPE; exec \"\$@\"" _ "$@"; }

echo "-- the instrument"
eq "SIGPIPE is ignored under ign" "$(ign perl -e 'print $SIG{PIPE} // ""')" "IGNORE"
big="needle"$'\n'"$(awk 'BEGIN { for (i = 0; i < 6000; i++) print "- [ ] open item " i " with some text to it" }')"
export big
case "$(ign bash -c 'printf "%s\n" "$big" | grep -q needle' 2>&1)" in
  *"roken pipe"*) ok "a long value piped into grep -q prints the line here" ;;
  *) bad "a long value piped into grep -q prints the line here" "it did not — nothing below can go red" ;;
esac

echo "-- RULE: no function of the suite feeds a reader that stops early"
cat > "$TMP/rule.py" <<'PYEOF'
import glob, os, re, sys
root = sys.argv[1]
files = [f for p in ("plugins/*/scripts/*", "plugins/*/lib/*", "plugins/*/bin/*", "scripts/*", ".githooks/*")
         for f in sorted(glob.glob(os.path.join(root, p))) if os.path.isfile(f)]
text = {}
for f in files:
    s = open(f, encoding="utf-8", errors="replace").read()
    if re.match(r"#!.*\b(ba|z)?sh\b", s) or f.endswith(".sh"):
        text[f] = s
names = {n for s in text.values() for n in re.findall(r"^([A-Za-z_]\w*)\(\)", s, re.M)}
early = r"(?:[A-Z_]+=\S*\s+)*(?:head\b|grep\s+(?:-\S+\s+)*-[A-Za-z]*[qm]|sed\s+(?:-\S+\s+)*'?[^'|]*\dq|awk\b(?:(?!END).)*\bexit\b)"
call = re.compile(r"(?:^|[;&{!]|\b(?:if|then|do|else|while|until|elif)\s)\s*(?:\w+=\S*\s+)*(?:"
                  + "|".join(sorted(names, key=len, reverse=True)) + r")(?:\s[^|;&]*)?\|\s*" + early)
def hit(l):
    # Innermost parentheses first: a function in the argument of a command, or in <( ), is not the writer.
    while True:
        m = re.search(r"\(([^()]*)\)", l)
        if not m: return bool(call.search(l))
        if call.search(m.group(1)): return True
        l = l[:m.start()] + "_" + l[m.end():]
for f, s in text.items():
    lines = s.split("\n"); i = 0
    while i < len(lines):
        j = i; l = lines[i]
        while re.search(r"[^|]\|\s*$|\\$", l) and j + 1 < len(lines):
            j += 1; l = re.sub(r"\\$", "", l) + " " + lines[j].strip()
        if not l.lstrip().startswith("#") and hit(l):
            print("%s:%d: %s" % (os.path.relpath(f, root), i + 1, l.strip()[:150]))
        i = j + 1
PYEOF
eq "every such reader reads to the end: sed -n 1p, or the value taken whole" "$(python3 "$TMP/rule.py" "$ROOT")" ""
mkdir -p "$TMP/planted/scripts"
printf '#!/bin/bash\nlist() { echo a; echo b; }\nx="$(list "$1" | head -1)"\nlist \\\n  | grep -qxF a\nlist | awk "{ print; exit }"\n# list | head -1\nlist | sed -n 1p\nlist | awk "{ f = 1 } END { exit !f }"\nprintf a | head -1\nsort "$(list)" | head -1\ndiff <(list) x | head -1\nif ! list | grep -q a; then :; fi\n' > "$TMP/planted/scripts/p.sh"
eq "RED: planted, four of them are named and no other line" "$(python3 "$TMP/rule.py" "$TMP/planted" | cut -d: -f2 | tr '\n' ' ')" "3 4 6 13 "

echo "-- HOOKS: a 300 KB payload, SIGPIPE ignored"
P="$TMP/proj"; mkdir -p "$P/docs/tasks/big" "$P/meetings" "$TMP/plugins" "$TMP/nopy"
cp -R "$ROOT/plugins/." "$TMP/plugins/"
( cd "$P" && git init -q )
{ printf -- '---\ntitle: big\nslug: big\nstatus: in-progress\n---\n\n## Next actions\n\n'; printf '%s\n' "$big"; } > "$P/docs/tasks/big/workitem.md"
for t in bash sh grep sed awk cat tr mktemp date git printf head tail sort uniq wc find dirname basename cut env mv rm mkdir \
         readlink stat diff cp touch ls tee xargs cmp true false test expr [ realpath id uname jq ps paste seq sleep hostname; do
  t="$(type -P "$t")" && ln -sf "$t" "$TMP/nopy/${t##*/}"
done
fill="$(awk 'BEGIN { for (i = 0; i < 6000; i++) print "line " i " of an ordinary text, with words in it" }')"
# payloads <event> — one JSON per line; the tool, the path and the field a prefilter looks for come first.
payloads() {
  case "$1" in
    PreToolUse|PostToolUse)
      jq -nc --arg e "$1" --arg c "$P" --arg x "$fill" '
        {hook_event_name: $e, session_id: "t", cwd: $c} as $b
        | $b + {tool_name: "Bash", tool_input: {command: ("git commit -m x; ls a.eml docs/tasks/big/workitem.md comms/ # " + $x)}},
          $b + {tool_name: "Write", tool_input: {file_path: ($c + "/docs/tasks/big/workitem.md"), content: ("---\nstatus: done\ncovers: x\nchannel: mail\nsent: x\n---\n- [ ] a (due: 2026-01-01)\n" + $x)}},
          $b + {tool_name: "Write", tool_input: {file_path: ($c + "/comms/2026-01-01-x-out.md"), content: ("---\nchannel: mail\nsent: x\naway: x\n---\n" + $x)}}' ;;
    *) jq -nc --arg e "$1" --arg c "$P" --arg x "$fill" '{hook_event_name: $e, source: "startup", session_id: "t", cwd: $c, prompt: $x, last_assistant_message: $x}' ;;
  esac
}
# hook <plugin root> <command> <PATH> — its payload on stdin; prints stdout and stderr.
hook() {
  local h; h="$(mktemp -d "$TMP/h.XXXXXX")"; mkdir "$h/tmp"
  ( cd "$P" && HOME="$h" TMPDIR="$h/tmp" CLAUDE_PROJECT_DIR="$P" CLAUDE_CODE_SESSION_ID=t VDM_INTERCOM_ROOT="$h/store" \
      CLAUDE_PLUGIN_ROOT="$1" PATH="$3" ign /bin/sh -c "$2" 2>&1 )
}
# one <n> <plugin root> <event> <command> — every payload of the event, under both PATHs.
one() {
  local p path
  while IFS= read -r p; do
    for path in "$PATH" "$TMP/nopy"; do hook "$2" "$4" "$path" <<<"$p"; done
  done < <(payloads "$3") > "$TMP/hook.$1"
}
# Four at a time: one after another they take minutes.
hooks=0; labels=()
for hj in "$TMP"/plugins/*/hooks/hooks.json; do
  pr="$(cd "$(dirname "$hj")/.." && pwd)"
  while IFS=$'\t' read -r ev cmd; do
    one "$hooks" "$pr" "$ev" "$cmd" &
    labels[hooks]="${pr##*/} $ev: ${cmd##*/}"; hooks=$((hooks+1))
    [ $((hooks % 4)) -ne 0 ] || wait
  done < <(jq -r '.hooks | to_entries[] | .key as $e | .value[].hooks[] | [$e, .command] | @tsv' "$hj" | sort -u)
done
wait
for ((i = 0; i < hooks; i++)); do quiet "${labels[i]}" "$(cat "$TMP/hook.$i")"; done
[ "$hooks" -ge 10 ] && ok "$hooks hook commands ran" || bad "hook commands ran" "only $hooks were found"
out="$(hook "$TMP" 'cat | sed "s/,/,\n/g" >/dev/null; printf "%s\n" "$big" | grep -q needle' "$PATH" <<<'{}')"
case "$out" in *"roken pipe"*) ok "RED: a hook that pipes a long value into grep -q is heard" ;; *) bad "RED: a hook that pipes a long value into grep -q is heard" "[$out]" ;; esac

echo "-- PLACES"
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT" "$CLAUDE_CONFIG_DIR/projects" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"; chmod +x "$TMP/bin/vdx"; export PATH="$TMP/bin:$PATH"
S="$ROOT/plugins/vdm/scripts"; IC="$S/intercom.sh"
for a in hop-a hop-b; do
  mkdir -p "$TMP/$a"; git -C "$TMP/$a" init -q; git -C "$TMP/$a" remote add origin "git@example.com:acme/$a.git"
  ( cd "$TMP/$a" && bash "$IC" register --name "$a" --describe "fixture $a" >/dev/null 2>&1 )
done

# `reply`, the brief's own case: the ball is the first of thousands of open items.
mkdir -p "$TMP/hop-b/docs/tasks/big"; cp "$P/docs/tasks/big/workitem.md" "$TMP/hop-b/docs/tasks/big/workitem.md"
printf 'Do it.\n' > "$TMP/body.md"
sed -i.bak 's/^needle$/- [ ] needle in the first item/' "$TMP/hop-b/docs/tasks/big/workitem.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b job --body "$TMP/body.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && ign bash "$IC" reply job --done "half" --ball "hop-b — needle in the first item" --ball "hop-b — not written down" 2>&1 )"
quiet "RED: reply, a ball held by the first of 6000 open items" "$out"
case "$out" in *"- [ ] needle in"*) bad "…that ball is found" "$out" ;; *"- [ ] not written down"*) ok "…that ball is found, the other is named" ;; *) bad "…the other ball is named" "$out" ;; esac

# A writer of two lines, the reader gone after the first.
slow='. "$1/intercom-common.sh"; intercom_checkouts() { echo /one; sleep 0.2; echo /two; }; _intercom_mail_clone x'
out="$(ign bash -c "$slow" _ "$S" 2>&1)"
eq "RED: the first of two checkouts, written one at a time" "$out" "/one"

# A letter filed in a crystal: the list of what every crystal holds.
filed='. "$1/intercom-common.sh"; R="$2"; resolve_crystal_roots() { echo "$R"; }
intercom_inbox_list() { echo /x/a-letter.md; }; intercom_filed_but_pending me'
mkdir -p "$TMP/roots/aa-$(printf 'x%.0s' $(seq 1 150))/references"
d="$(cd "$TMP"/roots/aa-*/references && pwd)"
printf -- '---\nintercom: v1\nslug: a-letter\n---\n' > "$d/0.md"
for i in $(seq 1 300); do printf -- '---\nintercom: v1\nslug: other-%s\n---\n' "$i" > "$d/ref-$i.md"; done
out="$(ign bash -c "$filed" _ "$S" "$TMP/roots" 2>&1)"
quiet "RED: a pending letter filed first among 300 references" "$out"
eq "…and where it is filed is said" "$(grep -c "^a-letter	$d/0.md\$" <<<"$out")" "1"

# The first session start in a transcript that holds many.
row="$(jq -nc --arg x "$fill" '{hookEvent: "SessionStart", type: "hook_success", content: ("[intercom] 🪪 You are `a` on `m`, started by an agent (`@vdx_by` hq)" + $x[0:9000])}')"
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do printf '%s\n' "$row"; done > "$TMP/t.jsonl"
out="$(ign bash -c '. "$1/intercom-common.sh"; _intercom_transcript_by "$2"' _ "$S" "$TMP/t.jsonl" 2>&1)"
eq "RED: who started a session, from the first of twenty start lines" "$out" "hq"

# A sidetrack whose item is the first of thousands, in both copies of the library.
{ printf -- '---\nstatus: in-progress\n---\n\n## Sidetracks\n\n### #1. held\n\n**Status:** open\n\n### #2. orphan\n\n**Status:** open\n\n## Next actions\n\n- [ ] Sidetrack #1: do it\n'; printf '%s\n' "$big"; } > "$TMP/side.md"
for l in vdm vdm-git; do
  fn="$(awk '/^[a-z_]+\(\) *\{/ { f = $1 } /Sidetrack #\$\{current_n\}/ { print f }' "$ROOT/plugins/$l/lib/crystal-path.sh" | tr -d '()' | sed -n 1p)"
  out="$(ign bash -c '. "$1"; "$2" "$3"' _ "$ROOT/plugins/$l/lib/crystal-path.sh" "$fn" "$TMP/side.md" 2>&1)"
  eq "RED: $l, a sidetrack with its item before 6000 others ($fn)" "$out" "#2. orphan"
done

# The linter's findings, more of them than a pipe holds.
python3 - "$TMP" <<'PYEOF'
import json, sys
t = sys.argv[1]
dl = "".join("### #%d / 2026-12-25 / Decision %d\n\ntext\n\n" % (i, i) for i in range(1, 1501))
body = "---\ntitle: big\nslug: big\nstatus: in-progress\nsession-type: other\ncreated: 2026-12-25\nlast-updated: 2026-12-25\n---\n\n# Big\n\n## Decision Log\n\n" + dl
json.dump({"tool_name": "Write", "cwd": t + "/proj", "tool_input": {"file_path": t + "/proj/docs/tasks/many/workitem.md", "content": body}}, open(t + "/lint.json", "w"))
open(t + "/many.md", "w").write(body)
PYEOF
out="$( cd "$P" && CLAUDE_PROJECT_DIR="$P" ign bash "$S/crystal-lint.sh" --pre-hook 2>&1 < "$TMP/lint.json")"; rc=$?
quiet "RED: crystal-lint before a write, findings by the thousand" "$out"
eq "…still blocks" "$rc" "2"
mkdir -p "$P/docs/tasks/many"; cp "$TMP/many.md" "$P/docs/tasks/many/workitem.md"
out="$( cd "$P" && jq -nc --arg c "$P" '{tool_name: "Bash", session_id: "t", cwd: $c, tool_input: {command: "sed -i s/a/b/ docs/tasks/many/workitem.md"}}' \
        | CLAUDE_PROJECT_DIR="$P" ign bash "$S/crystal-lint.sh" --bash-hook 2>&1 )"
quiet "RED: crystal-lint after a Bash command, the same" "$out"
case "$out" in *many*) ok "…still names the file" ;; *) bad "…still names the file" "$(head -c 300 <<<"$out")" ;; esac

# The generated layer of a tree of meetings, far behind.
cp -R "$ROOT/plugins/vdm-comms" "$TMP/comms"
printf 'import sys\nfor i in range(3000): print("  update meetings/2026-01-01-a-meeting-%%04d/index.md" %% i)\nsys.exit(1)\n' > "$TMP/comms/scripts/comms-index.py"
out="$( cd "$P" && CLAUDE_PROJECT_DIR="$P" ign bash "$TMP/comms/scripts/comms-index-check.sh" 2>&1 </dev/null )"
quiet "RED: 3000 artefacts behind" "$out"
eq "…the first three by name, as before" "$(grep -c '^        update meetings/' <<<"$out")" "3"

# The pre-commit's triggers, on a commit of a whole tree: each condition, run as written.
staged="$(printf '%s\n' plugins/vdm/lib/x.sh plugins/vdm/lib/owner_turns.py plugins/vdm/lib/transcript-lines.pl plugins/vdm/lib/layer_write.py plugins/vdm/scripts/intercom.sh plugins/vdm/skills/a/SKILL.md evals/a/b/graders/x \
  evals/intercom/x scripts/check-x.sh scripts/pii-gate.sh scripts/eval-suite.sh scripts/run-suites.sh tests/x.test.sh PROJECT_CHANGELOG.md
  awk 'BEGIN { for (i = 0; i < 6000; i++) print "docs/a/long/enough/path/number-" i ".md" }')"
export staged
n=0
while IFS= read -r c; do
  c="${c#if }"; c="${c%%; then*}"; n=$((n+1))
  out="$(ign bash -c "$c" 2>&1)"; rc=$?
  [ "$rc" = 0 ] && [ -z "$out" ] || bad "RED: a trigger on 6000 staged files" "rc $rc, [$out] — $c"
done < <(cat "$ROOT/.githooks/pre-commit" "$ROOT/scripts/check-eval-coupling.sh" | grep -E '^( +|if )(printf .*"\$staged" \| )?grep -q.*staged|^(if|  ) *printf .*"\$staged" \| grep -q')
[ "$n" -ge 13 ] && ok "RED: $n triggers of the pre-commit on 6000 staged files" || bad "the triggers were found" "$n"

echo
echo "broken-pipe: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
