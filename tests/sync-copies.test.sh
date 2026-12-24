#!/bin/bash
# sync-copies.test.sh — a Syncthing conflict copy beside a file of the commit stops
# the prep; the rule by which Syncthing names a copy, and the prep that asks it.
#
# Field cases (2026-10-30, 11-11, 11-17): two sessions on two machines edited one
# file within minutes. Syncthing kept one version and laid the other beside it as
# `<stem>.sync-conflict-<date>-<time>-<device><ext>`. The one that stayed stood on an
# older base; committed, it undid an entry of HEAD and lost the other session's work.
#
# Run: bash tests/sync-copies.test.sh          (exit 0 = all pass)
#      bash tests/sync-copies.test.sh <part>…   one part, or several
# The parts share nothing, so with no argument they run at the same time.
#
# @see plugins/vdm-git/lib/sync-copies.sh
# @see docs/tasks/git-guard-worktree-sync-conflict/workitem.md — DL #3, #4

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_GUARD_SYNC_CHECK=off
unset GIT_GUARD_SHORT_DIR XDG_STATE_HOME 2>/dev/null || true

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$REPO_ROOT/plugins/vdm-git}"
PREP="$PLUGIN/bin/git-guard-prepare"
LIB="$PLUGIN/lib/sync-copies.sh"

PARTS="names beside forms rest"
if [ $# -eq 0 ]; then
  OUT=$(mktemp -d 2>/dev/null || mktemp -d -t synccopiesout); trap 'rm -rf "$OUT"' EXIT
  for part in $PARTS; do bash "${BASH_SOURCE[0]}" "$part" > "$OUT/$part" 2>&1 & done
  wait
  PASS=0; FAIL=0
  for part in $PARTS; do
    cat "$OUT/$part"
    # A part that died before its last line is a failure, not a zero.
    read -r p f < <(sed -n 's/^part [a-z]*: \([0-9]*\) passed, \([0-9]*\) failed$/\1 \2/p' "$OUT/$part")
    [ -n "${f:-}" ] || { echo "  ✗ part $part did not reach its end"; p=0 f=1; }
    PASS=$((PASS + p)); FAIL=$((FAIL + f)); p="" f=""
  done
  printf '\nsync-copies: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]; exit
fi

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: ${2:0:400}" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t synccopies)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export HOME="$TMP/home" TMPDIR="$TMP/tmp"; mkdir -p "$HOME" "$TMPDIR"
S="sync-conflict-20261103-143329-N223K43"

# fresh <name> — a repository on `main`: a.md, b.md, sub/x.md, sub/y.md committed.
fresh() {
  D="$TMP/$1"; mkdir -p "$D/sub"
  export GIT_GUARD_STATE_DIR="$TMP/state-$1"
  cd "$D" || exit 1
  git init -q .; git symbolic-ref HEAD refs/heads/main
  git config user.email t@t; git config user.name t
  for f in a.md b.md sub/x.md sub/y.md; do printf 'old\n' > "$f"; done
  git add .; git commit -qm base
}
mine() { CLAUDE_CODE_SESSION_ID=mine "$PREP" "$@"; }
lines_on_disk() { find "$GIT_GUARD_STATE_DIR" -name '*-commit-*.txt' 2>/dev/null | grep -c .; }
# refused <what> <copy> <args…> — the prep refuses, names the copy, prepares nothing;
# --check says the same.
refused() {
  local what="$1" copy="$2" out rc n; shift 2
  n=$(lines_on_disk)
  out=$(mine "[*] mine" "$@" 2>&1); rc=$?
  eq "RED ($what): the prep refuses" "$rc" "1"
  says "RED ($what): …over a conflict copy" "$out" "a Syncthing conflict copy lies beside a file of this commit"
  says "RED ($what): …named" "$out" "$copy"
  says_not "RED ($what): …no line" "$out" "git commit -F"
  eq "RED ($what): …and none on disk" "$(lines_on_disk)" "$n"
  out=$(mine --check "$@" 2>&1); rc=$?
  eq "RED ($what): --check refuses too" "$rc" "1"
  says "RED ($what): …naming it" "$out" "$copy"
}
passes() {
  local what="$1" out rc; shift
  out=$(mine --supersede "[*] mine" "$@" 2>&1); rc=$?
  eq "($what): prepared as before" "$rc" "0"
  says "($what): …with its line" "$out" "git commit -F"
}

part_names() {
echo "== how Syncthing names a copy =="
# lib/model/folder_sendrecv.go, conflictName: the name up to filepath.Ext — from the
# last dot, a leading one included — then ".sync-conflict-" + date-time + "-" + the
# device's short id, then the extension. The id is empty where the author is unknown.
if [ -f "$LIB" ]; then . "$LIB"; else bad "RED: the rule is in lib/sync-copies.sh" "no such file"; return; fi
d="$TMP/names"; mkdir -p "$d"
# of <file> <copy> — the copy is recognised as that file's.
of() {
  rm -rf "$d"; mkdir -p "$d"; : > "$d/$2"; sync_copies_in "$d"
  eq "$2" "${SYNC_COPIES[*]-} | ${SYNC_OF[*]-}" "$2 | $1"
}
of "workitem.md"     "workitem.$S.md"
of "Makefile"        "Makefile.$S"
of ".gitignore"      ".$S.gitignore"
of ".env.local"      ".env.$S.local"
of "a.tar.gz"        "a.tar.$S.gz"
of "two words.md"    "two words.$S.md"
of "заметка.md"      "заметка.$S.md"
of "note.v1.2"       "note.v1.$S.2"
of "a-b_c.md"        "a-b_c.$S.md"
of "a.md"            "a.sync-conflict-20261103-143329-.md"
of "a.md"            "a.sync-conflict-20261103-143329.md"
none() { rm -rf "$d"; mkdir -p "$d"; : > "$d/$1"; sync_copies_in "$d"; eq "not a copy: $1" "${#SYNC_COPIES[@]}" "0"; }
none "about.sync-conflict-files.md"
none "a.sync-conflict-20261103.md"
none "a.md"
none ".gitignore"
sync_copies_in "$TMP/no-such-directory"; eq "a directory that is not there: nothing" "${#SYNC_COPIES[@]}" "0"
eq "the copies of the rule are one file" "$(cat "$LIB" | sed 's|plugins/[a-z-]*/lib|X|' | git hash-object --stdin)" \
  "$(cat "$REPO_ROOT/plugins/vdm/lib/sync-copies.sh" | sed 's|plugins/[a-z-]*/lib|X|' | git hash-object --stdin)"
}

part_beside() {
echo "== a copy beside a file of the commit =="
fresh plain; printf 'mine\n' > a.md; git add a.md; printf 'theirs\n' > "a.$S.md"
refused "staged, no list" "a.$S.md"
out=$(mine "[*] mine" 2>&1)
says "RED: …the three versions: HEAD" "$out" "git show HEAD:'a.md'"
says "RED: …the copy against the file" "$out" "diff 'a.md' 'a.$S.md'"
says "RED: …the copy may hold the only one left" "$out" "may be the only one left"
says "RED: …the one that stayed may undo HEAD" "$out" "may be older than HEAD"
after=${out#*"delete the copy"}
says "RED: …deleting comes after merging" "${out%"$after"}" "Bring the three together"
eq "…the index is as it was" "$(git diff --cached --name-only)" "a.md"
eq "…and the copy still there" "$(cat "a.$S.md")" "theirs"
rm -f "a.$S.md"; passes "the copy gone"

fresh others; printf 'mine\n' > a.md; git add a.md; printf 'theirs\n' > "b.$S.md"; printf 'theirs\n' > "sub/a.$S.md"
passes "a copy beside a file the commit does not touch"
fresh namesake; printf 'mine\n' > a.md; printf 'mine\n' > sub/x.md; git add .; printf 'theirs\n' > "sub/a.$S.md"
passes "a copy in another directory of the commit, of a file with the same name"
fresh listed; printf 'mine\n' > a.md; printf 'mine\n' > b.md; git add .; printf 'theirs\n' > "b.$S.md"
passes "a copy beside a staged file that is not in the list" -- a.md
fresh listed-both; printf 'mine\n' > a.md; printf 'mine\n' > b.md; git add .; printf 'theirs\n' > "b.$S.md"
refused "an explicit list" "b.$S.md" -- a.md b.md
fresh names-git; mkdir -p docs
for f in Makefile .gitignore .env.local a.tar.gz "docs/two words.md" "docs/заметка.md"; do printf 'x\n' > "$f"; done
git add .; git commit -qm more
for pair in "Makefile|Makefile.$S" ".gitignore|.$S.gitignore" ".env.local|.env.$S.local" "a.tar.gz|a.tar.$S.gz" \
            "docs/two words.md|docs/two words.$S.md" "docs/заметка.md|docs/заметка.$S.md"; do
  f=${pair%%|*}; c=${pair#*|}; printf 'mine\n' > "$f"; git add "$f"; printf 'theirs\n' > "$c"
  out=$(mine --check -- "$f" 2>&1); says "RED: $f" "$out" "$c"
  rm -f "$c"
done
# git keeps a name composed; on a Mac the sync tool may write it decomposed.
if python3 - "$S" <<'EOF'
import os, sys, unicodedata
open("docs/" + unicodedata.normalize("NFC", "чай.md"), "w").write("x\n")
open("docs/" + unicodedata.normalize("NFD", "чай.") + sys.argv[1] + ".md", "w").write("theirs\n")
sys.exit(0 if os.path.exists("docs/" + unicodedata.normalize("NFD", "чай.md")) else 1)
EOF
then
  git add docs/чай.md
  says "RED: a name decomposed by the disk" "$(mine --check -- docs/чай.md 2>&1)" "conflict copy lies beside"
fi
}

part_forms() {
echo "== every way a path gets into the commit =="
fresh from-sub; printf 'mine\n' > sub/x.md; git add .; printf 'theirs\n' > "sub/x.$S.md"; cd sub || exit 1
refused "a list from a subdirectory" "sub/x.$S.md" -- x.md
refused "an absolute path" "sub/x.$S.md" -- "$D/sub/x.md"
refused "no list, from a subdirectory" "sub/x.$S.md"
cd ..
refused "a directory" "sub/x.$S.md" -- sub/
refused "the whole tree" "sub/x.$S.md" -- .
out=$(mine --check -- sub/x.md sub 2>&1)
eq "RED: …named once" "$(printf '%s\n' "$out" | grep -c "• sub/x.md")" "1"
fresh deleted; git rm -q a.md; printf 'theirs\n' > "a.$S.md"
refused "a deleted file" "a.$S.md"
says "RED: …it is said to be deleted" "$(mine --check 2>&1)" "deleted in this commit"
fresh dir-gone; git rm -rq sub; passes "a deleted file whose directory is gone"
fresh moved; git mv a.md c.md; printf 'theirs\n' > "a.$S.md"; refused "a renamed file, by its old name" "a.$S.md"
fresh moved-dir; git mv sub/x.md sub/z.md; printf 'theirs\n' > "sub/x.$S.md"; refused "a rename under a listed directory" "sub/x.$S.md" -- sub
fresh kept; printf 'theirs\n' > "a.$S.md"; printf 'mine\n' > b.md; git add b.md
refused "a listed file that equals HEAD: the edit may be in the copy" "a.$S.md" -- a.md b.md
fresh untracked; printf 'a.md\n' > .gitignore; git add .gitignore; git rm -q --cached a.md; printf 'theirs\n' > "a.$S.md"
refused "untracked, the whole-index form" "a.$S.md"
fresh merge; git switch -q -c side; printf 'side\n' > sub/y.md; git commit -qam side; git switch -q main
printf 'main\n' > b.md; git commit -qam main; git merge -q --no-ff --no-commit side >/dev/null 2>&1; printf 'theirs\n' > "sub/y.$S.md"
refused "a merge" "sub/y.$S.md"
mkdir -p .claude; printf '{"git-guard":{"assistant":["commit"]}}\n' > .claude/vdm-plugins.json
git merge --abort; git add .claude; git commit -qm grant; git merge -q --no-ff --no-commit side >/dev/null 2>&1
before=$(git rev-parse HEAD)
says "RED: a merge under the grant, --whole-index" "$(mine --whole-index "[*] merge" 2>&1)" "sub/y.$S.md"
eq "RED: …nothing committed" "$(git rev-parse HEAD)" "$before"
git merge --abort; printf 'mine\n' > a.md; git add a.md; printf 'theirs\n' > "a.$S.md"
says "RED: a commit under the grant" "$(mine "[*] mine" -- a.md 2>&1)" "a.$S.md"
eq "RED: …nothing committed" "$(git rev-parse HEAD)" "$before"
}

part_rest() {
echo "== the rest =="
# Syncthing replaced the file after it was staged. "git add accepts the work-tree
# version" is then the wrong advice: the copy is said first.
fresh replaced; printf 'mine\n' > a.md; git add a.md; printf 'theirs\n' > a.md; printf 'mine\n' > "a.$S.md"
refused "the file replaced under the index" "a.$S.md"
fresh same; printf 'mine\n' > a.md; git add a.md; printf 'mine\n' > "a.$S.md"
says "RED: a copy with the same content is said to be the same" "$(mine --check 2>&1)" "the same content as the file"
fresh link; printf 'x\n' > AGENTS.md; git add .; git commit -qm agents; ln -s AGENTS.md CLAUDE.md; git add CLAUDE.md; printf 'theirs\n' > "AGENTS.$S.md"
passes "a link beside the copy of the file it points to"
fresh waits; printf 'mine\n' > a.md; git add a.md; mine "[*] first" >/dev/null 2>&1; printf 'theirs\n' > "a.$S.md"
out=$(mine --supersede "[*] second" 2>&1)
says "RED: --supersede is refused over a copy" "$out" "a.$S.md"
says "…and the waiting line is not touched" "$(mine --pending 2>/dev/null)" "[*] first"
says "RED: --check of the waiting line names the copy" "$(mine --check 2>&1)" "a.$S.md"
fresh cost; for i in $(seq 1 20); do printf 'x\n' > "f$i.md"; printf 'x\n' > "sub/f$i.md"; done; git add .
eq "RED: forty files in two directories: each is read once" \
  "$(CLAUDE_CODE_SESSION_ID=mine bash -x "$PREP" --check 2>&1 | grep -c '^+* sync_copies_in ')" "2"
rm -rf "$TMP/plugin"; cp -R "$PLUGIN" "$TMP/plugin"; rm -f "$TMP/plugin/lib/sync-copies.sh"
says "RED: the rule missing from the plugin is said, not passed over" "$("$TMP/plugin/bin/git-guard-prepare" --check 2>&1)" "conflict copies beside its files were not looked for"
}

TOTAL=0
for part in "$@"; do
  PASS=0; FAIL=0
  "part_$part"
  printf 'part %s: %d passed, %d failed\n' "$part" "$PASS" "$FAIL"
  TOTAL=$((TOTAL + FAIL))
done
[ "$TOTAL" -eq 0 ]
