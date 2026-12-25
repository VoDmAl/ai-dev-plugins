#!/bin/bash
# crystal-entry.test.sh — a commit that may change where to start on a crystal and
# leaves its block «С чего браться» as it was: `git-guard-prepare` says so.
#
# The session start prints the first step of the block as the crystal's own word
# (tests/crystal-hydrate.test.sh). A session that takes a decision and forgets the block
# hands the next one a step that is done or dropped, and nothing on the screen tells a
# stale block from a fresh one. The comparison is of two artifacts: what enters the
# commit and HEAD.
#
# What this file holds:
#   - a new Decision Log entry, or a step of the block closed or dropped, with the block
#     untouched → a warning, the line or the commit as without it, exit 0;
#   - silence for everything else, each beside a control that speaks;
#   - what is compared is what enters the commit, not what lies on disk;
#   - the start of vdm and this check read one block.
#
# Run: bash tests/crystal-entry.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm-git/lib/crystal-entry-check.sh
# @see plugins/vdm-git/lib/crystal-entry.sh
# @see docs/tasks/crystal-entry-point/workitem.md — DL #8, #9

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_GUARD_SYNC_CHECK=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$REPO_ROOT/plugins/vdm-git}"
VDM="${VDM_PLUGIN:-$REPO_ROOT/plugins/vdm}"
PREP="$PLUGIN/bin/git-guard-prepare"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /'; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"${2:0:900}" ;; esac; }
has_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3"$'\n'"${2:0:900}" ;; *) ok "$1" ;; esac
}
WARN="was not touched"

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t crystalentry)
TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" GIT_GUARD_SHORT_DIR="$TMP/short"; mkdir -p "$HOME"

BLOCK='**С чего браться (2026-01-10):**

1. Измерить очередь на второй машине
2. Написать разбор конверта, красный тест
   первым
3. Отправить итог отправителю брифа'
ITEMS='- [ ] Измерить очередь на второй машине, числа в журнал
- [ ] Разбор конверта: написать красный тест, затем код
- [ ] Перевести справку команды на английский
- [ ] Итог отправителю брифа: письмо с версией'
LOG='### #1 / 2026-01-01 / Очередь одна

**Source:** user'
# card <block> <log> <sidetracks> <items> [<status>]
card() {
  printf -- '---\nslug: x\nstatus: %s\nlast-updated: 2026-01-10\n---\n\n# x\n\n## Текущая модель\n\n%s\n\n- **Известно.** x\n\n## Decision Log\n\n%s\n\n## Sidetracks\n\n%s\n\n## Next actions\n\n%s\n' \
    "${5:-in-progress}" "$1" "$2" "$3" "$4"
}
N=0
# repo [<config json>] [<path of the crystal>] — a repository whose HEAD holds the
# crystal: D, W (its path), and git-guard's own files beside it. The plain one is made
# once and copied. The search for documents left behind is off: a python a prep, and
# tests/git-guard-prepare.test.sh is about it.
repo() {
  N=$((N+1)); D="$TMP/r$N"; W="${2:-docs/tasks/queue/workitem.md}"
  export GIT_GUARD_STATE_DIR="$TMP/state$N"
  if [ $# -eq 0 ] && [ -d "$TMP/plain" ]; then cp -R "$TMP/plain" "$D"; cd "$D" || exit 1; return; fi
  mkdir -p "$D/$(dirname "$W")" "$D/.claude"; cd "$D" || exit 1
  git init -q .; git config user.email t@t; git config user.name t; git config commit.gpgsign false
  printf '%s\n' "${1:-$PLAIN}" > .claude/vdm-plugins.json
  printf 'base\n' > a.txt
  card "$BLOCK" "$LOG" 'none' "$ITEMS" > "$W"
  git add -A; git commit -qm base
  [ $# -gt 0 ] || cp -R "$D" "$TMP/plain"
}
PLAIN='{"docs-sync":{"enabled":false}}'
prep() { OUT=$("$PREP" "$@" 2>&1); RC=$?; }
NEWLOG="$LOG

### #2 / 2026-01-11 / Очередь по машинам, без общей

**Source:** user"
# speaks <what> / silent <what> — the last prep, which must have gone through.
speaks() { eq "$1: prepared all the same" 0 "$RC"; has "RED: $1" "$OUT" "$WARN"; }
silent() { eq "$1: prepared" 0 "$RC"; has_not "$1: silent" "$OUT" "$WARN"; }

echo "== a new Decision Log entry, the block as it was =="
repo; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep '[*] decide' -- "$W"
speaks "a new entry and an untouched block"
has "…the crystal is named" "$OUT" "docs/tasks/queue/workitem.md"
has "…and the entry" "$OUT" "#2 / 2026-01-11 / Очередь по машинам, без общей"
has "…and the step the next session will be told" "$OUT" "▶ Измерить очередь на второй машине"
has "…and both ways out" "$OUT" "set today's date"
has "…the line is still handed off" "$OUT" "git commit -F"
has "…and preparing again is named, for the line is not run yet" "$OUT" "--supersede"
has_not "…the old entry is not" "$OUT" "Очередь одна"
prep --check -- "$W"
speaks "--check says the same"
has_not "…with no line to replace" "$OUT" "--supersede"

card "${BLOCK/2026-01-10/2026-01-11}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep --supersede '[*] decide' -- "$W"
silent "the date alone was renewed: the order was read and stands"
card "${BLOCK/2026-01-10/2026-01-11, по решению #2}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep --supersede '[*] decide' -- "$W"
silent "…or with a remark after it"
card "${BLOCK/Измерить/Посчитать}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep --supersede '[*] decide' -- "$W"
silent "a step was rewritten"
card "${BLOCK/   первым/   вторым}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep --supersede '[*] decide' -- "$W"
silent "…or the second line of a later step"
card "${BLOCK/3. Отправить итог отправителю брифа/}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep --supersede '[*] decide' -- "$W"
silent "…or the last step dropped"

git reset -q; card "${BLOCK/2026-01-10/2026-01-10, по решению #1}" "$LOG" 'none' "$ITEMS" > "$W"; git add "$W"; git commit -qm remark
card "${BLOCK/2026-01-10/2026-01-10, по решению #1}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep --supersede '[*] decide' -- "$W"
speaks "a block whose date carries a remark, untouched"

echo "== an item closed or dropped =="
shut() { repo; card "$BLOCK" "$LOG" 'none' "$1" > "$W"; git add "$W"; prep '[*] work' -- "$W"; }
shut "${ITEMS/- \[ \] Измерить/- [x] 2026-01-11. Измерить}"
speaks "the item of step 1 closed"
has "…named, with the step it was" "$OUT" "step 1"
has_not "…and no entry is made up" "$OUT" "Decision Log"
shut "${ITEMS/- \[ \] Разбор конверта: написать красный тест, затем код
/}"
speaks "the item of step 2 dropped"
has "…with its step" "$OUT" "step 2"
shut "${ITEMS/- \[ \] Перевести/- [x] Перевести}"
silent "an item that is no step of the block closed"
repo; short="${BLOCK/на второй машине/на той и на этой машине}"
card "$short" "$LOG" 'none' "$ITEMS
- [ ] Справка на той и на другой странице" > "$W"; git add "$W"; git commit -qm short
card "$short" "$LOG" 'none' "$ITEMS" > "$W"; git add "$W"; prep '[*] work' -- "$W"
silent "…nor one that shares only the little words with a step"
shut "${ITEMS/числа в журнал/числа и время в журнал}"
silent "an open item reworded"
shut "- [ ] Измерить очередь на второй машине ещё раз, под нагрузкой
${ITEMS/- \[ \] Измерить/- [x] Измерить}"
speaks "a step closed, and one like it opened"
shut "- [ ] Измерить очередь на второй машине ещё раз, под нагрузкой
${ITEMS/- \[ \] Измерить очередь на второй машине, числа в журнал/- [x] 2026-01-11. Измерить очередь на второй машине: 412 писем, числа в журнале}"
speaks "…closed with its result written in"

echo "== what is no change of the order =="
shut "$ITEMS
- [ ] Новый пункт об очереди на второй машине"
silent "a new item"
repo; card "$BLOCK" "$LOG" '### #7. Побег

**Status:** open' "$ITEMS
- [ ] Sidetrack #1: решить" > "$W"; git add "$W"
prep '[*] bud' -- "$W"
silent "a new sidetrack, whose card is numbered as an entry is"
repo; card "$BLOCK" "$NEWLOG" 'none' "${ITEMS//\[ \]/[x]}" done > "$W"; git add "$W"
prep '[*] close' -- "$W"
silent "a crystal closed in this commit"
repo; card '- x' "$LOG" 'none' "$ITEMS" > "$W"; git add "$W"; git commit -qm 'no block'
card '- x' "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"; prep '[*] x' -- "$W"
silent "a crystal without a block"
card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"; prep --supersede '[*] x' -- "$W"
silent "…or one that gets its block now"
repo; mkdir -p docs/tasks/fresh; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > docs/tasks/fresh/workitem.md
git add docs; prep '[*] new' -- docs/tasks/fresh/workitem.md
silent "a new crystal"
repo; git rm -q "$W"; prep '[*] gone' -- "$W"
silent "a deleted crystal"
repo; git mv docs/tasks/queue docs/tasks/line; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > docs/tasks/line/workitem.md
git add docs; prep '[*] renamed'
silent "a renamed crystal"
repo; printf 'more\n' >> a.txt; git add a.txt; prep '[*] code' -- a.txt
silent "a commit without crystals"
repo '' docs/notes/workitem.md; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"; prep '[*] x' -- "$W"
silent "a file outside every crystal root"

echo "== the words that are no block =="
# A HEAD whose block is not one, then a new entry.
for kind in quote fence comment log unfilled prose; do
  l=$LOG; n=$NEWLOG
  case "$kind" in
    quote)    b=$(printf '%s\n' "$BLOCK" | sed 's/^/> /') ;;
    fence)    b=$(printf '```\n%s\n```' "$BLOCK") ;;
    comment)  b=$(printf '<!--\n%s\n-->' "$BLOCK") ;;
    log)      b='- x'; l="$LOG

$BLOCK"; n="$l${NEWLOG#"$LOG"}" ;;
    unfilled) b='**С чего браться (2026-01-10):**

1. {{FIRST_STEP}}' ;;
    prose)    b='**С чего браться (2026-01-10):**

Словами, без списка.' ;;
  esac
  repo; card "$b" "$l" 'none' "$ITEMS" > "$W"; git add "$W"; git commit -qm shape
  card "$b" "$n" 'none' "$ITEMS" > "$W"; git add "$W"; prep '[*] x' -- "$W"
  silent "in a HEAD where the block is only in shape: $kind"
  start=$(bash -c '. "$1/lib/crystal-path.sh"; . "$1/lib/crystal-hydrate-start.sh"; printf "%s\n" "$2" | crystal_start_batch' _ "$VDM" "$W" | tr -d '\002' | awk -F '\t' '$2 == "B"')
  eq "…and the session start sees none either" "" "$start"
done

echo "== what enters the commit, not what lies on disk =="
repo; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; printf 'more\n' >> a.txt; git add a.txt
prep '[*] code' -- a.txt
silent "the crystal changed on disk and not staged"
git add "$W"; prep --supersede '[*] code' -- a.txt
silent "…or staged and not named"
prep --supersede '[*] code'
speaks "…and named by the index as a whole"
repo; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"; git commit -qm 'entry in'
printf 'x\n' >> "$W"; git add "$W"; prep '[*] prose' -- "$W"
silent "an entry HEAD holds already is not new"
repo; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep '[*] whole directory' -- docs
speaks "a directory named instead of the file"
( cd docs/tasks && "$PREP" --supersede '[*] below' -- queue/workitem.md ) > "$TMP/out" 2>&1; RC=$?; OUT=$(cat "$TMP/out")
speaks "prepared from below the top"

echo "== where the assistant commits =="
GRANT='{"git-guard":{"assistant":["commit"]},"docs-sync":{"enabled":false}}'
repo "$GRANT"; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
before=$(git rev-parse HEAD)
prep '[*] decide' -- "$W"
speaks "the assistant's own commit"
if [ "$(git rev-parse HEAD)" != "$before" ]; then ok "…it is made: a warning, not a refusal"; else bad "…it is made: a warning, not a refusal" "$OUT"; fi
has "RED: …the outcome line, which is what a cut output keeps, says it too" "${OUT%%$'\n'*}" "С чего браться"
has "…and the next move is a commit of its own, not a new line" "$OUT" "next commit"
has_not "…so no --supersede" "$OUT" "--supersede"
card "${BLOCK/2026-01-10/2026-01-11}" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep '[*] block' -- "$W"
silent "the block's own commit"
has_not "…and its outcome line" "${OUT%%$'\n'*}" "С чего браться"
repo "$GRANT"
git checkout -qb side; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git commit -qam side
git checkout -q -; printf 'main\n' >> a.txt; git commit -qam main
git merge -q --no-ff --no-commit side >/dev/null 2>&1
prep --whole-index '[*] merge'
speaks "a merge, committed whole"

# Under --assume-unchanged neither git nor the helper sees the file on disk, and a merge
# takes the index: the two part, and the index is what is read.
repo "$GRANT"
git checkout -qb side; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git commit -qam side
git checkout -q -; printf 'main\n' >> a.txt; git commit -qam main
git merge -q --no-ff --no-commit side >/dev/null 2>&1
git update-index --assume-unchanged "$W"; git show "HEAD:$W" > "$W"
prep --whole-index '[*] merge'
speaks "the index is read, not the file on disk"

echo "== places and switches =="
repo '' 'docs/tasks/очередь писем/workitem.md'; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep '[*] x' -- "$W"
speaks "a path with a space and Cyrillic"
has "…the path is readable" "$OUT" "docs/tasks/очередь писем/workitem.md"
repo '' docs/tasks/flat.md; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep '[*] x' -- "$W"
speaks "a flat crystal"
repo '{"crystal":{"enabled":false},"docs-sync":{"enabled":false}}'; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
prep '[*] x' -- "$W"
silent "crystals switched off in the project"
# The plugin alone, as where vdm is not installed: nothing beside it on disk.
repo; card "$BLOCK" "$NEWLOG" 'none' "$ITEMS" > "$W"; git add "$W"
mkdir -p "$TMP/alone"; cp -R "$PLUGIN" "$TMP/alone/vdm-git"
OUT=$("$TMP/alone/vdm-git/bin/git-guard-prepare" '[*] x' -- "$W" 2>&1); RC=$?
speaks "vdm-git without vdm beside it"
rm -f "$TMP/alone/vdm-git/lib/crystal-entry-check.sh"
OUT=$("$TMP/alone/vdm-git/bin/git-guard-prepare" --supersede '[*] x' -- "$W" 2>&1); RC=$?
silent "…and with the check's file missing the line still comes"
( export LC_ALL=C; "$PREP" --withdraw 'x' >/dev/null 2>&1; "$PREP" '[*] x' -- "$W" ) > "$TMP/out" 2>&1; RC=$?; OUT=$(cat "$TMP/out")
speaks "under LC_ALL=C"
# One byte before the two-byte letters, so that the cut falls inside one.
long=a$(printf 'я%.0s' $(seq 1 400))
repo; card "${BLOCK/Измерить/$long}" "$LOG" 'none' "$ITEMS" > "$W"; git commit -qam long
card "${BLOCK/Измерить/$long}" "$NEWLOG $long" 'none' "$ITEMS" > "$W"; git add "$W"; prep '[*] x' -- "$W"
if printf '%s' "$OUT" | python3 -c 'import sys; t = sys.stdin.buffer.read().decode("utf-8"); sys.exit("▶ aяя" not in t or max(map(len, [l for l in t.split("\n") if "яяя" in l])) > 260)' 2>/dev/null; then
  ok "a long step is cut, and no letter is torn"
else bad "a long step is cut, and no letter is torn" "${OUT:0:900}"; fi

printf '\ncrystal-entry: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
