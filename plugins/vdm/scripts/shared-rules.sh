#!/bin/bash
# shared-rules.sh — SessionStart hook: the cross-project rules layer.
#
# The file ~/.claude/vdm/rules.md holds rules about how the assistant works —
# sources, evidence, dealing with the user — that are true in every project on
# this machine. This hook loads it into every session, whatever the project.
#
# Why a layer at all (field request, hq, 2026-09-18): /vdm:learn knew only
# project addresses — CLAUDE.md, docs/llm/, session memory. A lesson about the
# assistant itself was learned in one project and learned again in the next;
# the owner, working in more than ten of them, called it "being shown the same
# failure in every area I work in". Copying the rule into each CLAUDE.md is N
# copies that drift at the first edit; auto-memory is tied to one directory.
#
# Why a hook and not an @import in the global CLAUDE.md (user's choice,
# 2026-09-24): an import is an install step, and an install step is the one
# shape of mechanism this suite has measured as not happening — the harness
# registers hooks by itself, there is nothing to set up. The cost of the choice
# is named here rather than hidden: a harness that runs no plugin hooks (Qwen
# Code loads only the skills) does not get the layer.
#
# Plain stdout: for SessionStart the harness adds it to the context as is, so
# no JSON and no jq — a dependency here would silently drop the rules on a
# machine without it, which is the failure this layer exists to prevent.
#
# What rides: the heading and the FIRST PARAGRAPH of every `## ` rule — the
# rule itself (owner's choice, crystal hq-lessons-up DL #1). Anything below it
# is close to unread: of 5 132 transcripts on this machine, 7 sessions opened
# the file to apply a rule (2026-10-19), so the paragraph has to work alone
# (crystal rules-dream, DL #4).
# Why: the harness puts a hook's text output longer than about 10 000
# characters into a file and hands the session a 2 KB preview. Measured on this
# machine's transcripts 2026-10-07: the longest output that reached a session
# whole was 9 793 characters, the shortest one put away 10 017; and this hook
# was put away at 1 034 session starts in a week — the layer reached sessions
# as its header and half a rule. The whole file no longer fitted; its rules do.
#
# The budget is counted in BYTES: never fewer than the characters the harness
# counts, so it holds in any locale with no locale to rely on. A rule that does
# not fit is not cut in the middle — it is named in a closing line, so the
# session knows it exists and where to read it. A file with no `## ` rules is
# delivered by whole lines, as before.
#
# Two hook outputs, one layer (owner's word 2026-12-17, crystal
# learn-install-and-deep-pass, DL #4, #5). The threshold is the harness's per
# OUTPUT, not per session start: over 14 days on this machine the start hooks
# together delivered 18–19 thousand characters whole, while one output past ~10 000
# was put away. A deep pass that kept every behaviour came to 9 957 bytes, so the
# layer has a budget of MAX_BYTES and rides as two outputs of at most PART_BYTES
# each: this script plain, and `--part 2` registered beside it. Both read the same
# file and lay it out the same way; a rule rides whole in exactly one of them. An
# install landing between the two runs may show one rule twice or not at all, at
# that one session start.
#
# `--measure [FILE]` prints what the layer would carry against the budget — for
# /vdm:learn before it writes a rule — and exits 1 when something does not fit.
# `--layer [FILE]` prints the rules as a session receives them, both parts, without
# the headers, so a rewrite can be compared with the layer before it. FILE stands in
# for the live file — a candidate the rules writer has not installed yet — and
# is measured under the live file's header, since that is what will ride
# (crystal rules-dream, DL #3, #5).
#
# Never blocks. A file that exists but cannot be read is SAID, not skipped:
# "the rules did not load" and "there are no rules" must not look the same. So is a
# folder that is not there because its volume is not (lib/path-down.sh): such a session
# went without the layer to its end (crystal vdm-store-unreachable).
#
# @see plugins/vdm/skills/learn/SKILL.md — "→ Cross-project rules"
# @see docs/tasks/hq-lessons-up/workitem.md — DL #1

set -u

MODE="${1:-}"
case "$MODE" in
  --measure|--layer) ;;
  *) cat >/dev/null 2>&1 || true ;;   # drain the hook payload
esac
PART=1
[ "$MODE" = "--part" ] && [ "${2:-}" = "2" ] && PART=2

LIVE="$HOME/.claude/vdm/rules.md"
RULES="$LIVE"
case "$MODE" in --measure|--layer) [ -n "${2:-}" ] && RULES="$2" ;; esac
# The layer, both outputs and their headers. 12 000 until 2026-12-27: the second deep pass
# found nothing left to fold and ended above its own threshold (same crystal, DL #6, #7).
MAX_BYTES=14000
# One output: below the harness's ~10 000-character threshold with room for the header.
PART_BYTES=9000

if [ ! -e "$RULES" ]; then
  # shellcheck disable=SC1091
  . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/path-down.sh" 2>/dev/null
  if command -v vdm_path_down >/dev/null 2>&1 && down="$(vdm_path_down "$RULES" existing)"; then
    case "$MODE" in
      --measure|--layer) printf 'shared-rules: the rules are unavailable: %s\n' "$down" >&2; exit 1 ;;
    esac
    [ "$PART" = 1 ] && printf '[vdm] ⚠ Cross-project rules NOT loaded, the layer is unavailable: %s. That is not «no rules»: its volume may still be coming up. Before your first step that others will see, read %s whole; still unavailable — tell the user.\n' "$down" "$RULES"
    exit 0
  fi
fi
[ -e "$RULES" ] || { [ "$MODE" = "--measure" ] && echo "shared-rules: no rules file at $RULES"; exit 0; }
if [ ! -f "$RULES" ] || [ ! -r "$RULES" ]; then
  [ "$PART" = 1 ] && printf '[vdm] ⚠ Cross-project rules NOT loaded: %s exists but cannot be read.\n' "$RULES"
  exit 0
fi
grep -q '[^[:space:]]' "$RULES" 2>/dev/null || exit 0

header="$(printf '[vdm] Cross-project rules (%s). They hold in every project on this machine; follow them here as written, and do not copy them into a project'"'"'s CLAUDE.md.' "$LIVE")"
header2="$(printf '[vdm] Cross-project rules, continued (%s): the rest of the same layer.' "$LIVE")"
hbytes="$(printf '%s\n\n' "$header" | LC_ALL=C wc -c | tr -d ' ')"
h2bytes="$(printf '%s\n\n' "$header2" | LC_ALL=C wc -c | tr -d ' ')"

# render <part> — the layer's body: 1 or 2 one output, 0 both. Whole rules only;
# what does not fit is named, at the end of the last part.
render() {
  LC_ALL=C awk -v part="$1" -v total="$((MAX_BYTES - hbytes - h2bytes))" \
      -v room1="$((PART_BYTES - hbytes))" -v room2="$((PART_BYTES - h2bytes))" -v path="$RULES" '
    function keep() { if (insec) { n++; T[n] = title; P[n] = para } }
    /^## / { keep(); title = substr($0, 4); insec = 1; got = 0; para = ""; next }
    insec {
      if (got) next
      if ($0 ~ /^[ \t]*$/) { if (para != "") got = 1; next }
      para = (para == "" ? $0 : para "\n" $0); next
    }
    { pre[++np] = $0 }
    END {
      keep()
      reserve = 1200; used = 0; cut = 0
      if (n == 0) {
        # No `## ` rules: the file is delivered by whole lines, as it always was,
        # in the first output alone.
        if (part == 2) exit 0
        for (i = 1; i <= np; i++) {
          if (used + length(pre[i]) + 1 > room1 - 200) { cut = 1; break }
          print pre[i]; used += length(pre[i]) + 1
        }
        if (cut) printf "\n[vdm] ⚠ Truncated: the rules file has no `## ` rules and is longer than the layer carries (%d bytes). Read the rest in %s.\n", room1, path
        exit (cut ? 3 : 0)
      }
      for (i = 1; i <= n; i++) { B[i] = "## " T[i] "\n" P[i] "\n\n"; L[i] = length(B[i]) }
      # Which rules ride. The reserve is for the notice below, and it is held back
      # only when a rule is left out: held back every time, it made `--measure`
      # report 1 256 bytes free in a layer with 70 left, and a rule written on that
      # reading cut three others (crystal rules-retro, 2026-10-15). In order: once
      # one is left out, so is every rule after it.
      all = 0
      for (i = 1; i <= n; i++) all += L[i]
      room = (all <= total) ? total : total - reserve
      for (i = 1; i <= n; i++) {
        if (!cut && used + L[i] <= room) { W[i] = 1; used += L[i] } else { cut++; M[cut] = T[i] }
      }
      # Which output carries each: the first while it has room, then the second.
      # A rule the second has no room for either is left out and named.
      u1 = 0; u2 = 0; two = 0
      for (i = 1; i <= n; i++) {
        if (!W[i]) continue
        if (!two && u1 + L[i] <= room1) { O[i] = 1; u1 += L[i]; continue }
        two = 1
        if (u2 + L[i] <= room2 - (cut ? reserve : 0)) { O[i] = 2; u2 += L[i] }
        else { W[i] = 0; cut++; M[cut] = T[i] }
      }
      for (i = 1; i <= n; i++)
        if (W[i] && (part == 0 || part == O[i])) printf "%s", B[i]
      if (cut && part != 1) {
        line = sprintf("[vdm] ⚠ %d rule(s) did not fit the layer (%d bytes) — read them in %s:", cut, total, path)
        for (i = 1; i <= cut; i++) {
          if (length(line) + length(M[i]) + 4 > reserve - 200) { line = line sprintf(" … and %d more.", cut - i + 1); break }
          line = line (i == 1 ? " " : "; ") M[i]
        }
        print line
        print "Shorten first paragraphs: the first paragraph of a rule is the rule; reasons and cases go below it."
      }
      exit (cut ? 3 : 0)
    }' "$RULES"
}

if [ "$MODE" = "--layer" ]; then
  render 0
  exit 0
fi

# body <part> — render's output byte for byte (a command substitution would drop
# the trailing newlines the session receives), its exit code after the last `x`.
body() { render "$1"; printf 'x%s' "$?"; }

if [ "$MODE" = "--measure" ]; then
  body1="$(body 1)"; rc="${body1##*x}"; body1="${body1%x*}"
  body2="$(body 2)"; body2="${body2%x*}"
  part1=$(( hbytes + $(printf '%s' "$body1" | LC_ALL=C wc -c | tr -d ' ') ))
  part2=0
  [ -n "$body2" ] && part2=$(( h2bytes + $(printf '%s' "$body2" | LC_ALL=C wc -c | tr -d ' ') ))
  rules="$(grep -c '^## ' "$RULES")"
  printf 'shared-rules: the layer carries %s of %s bytes — %s rule(s), first paragraphs only, in outputs of %s and %s bytes (at most %s each); file %s bytes.\n' \
    "$((part1 + part2))" "$MAX_BYTES" "$rules" "$part1" "$part2" "$PART_BYTES" "$(LC_ALL=C wc -c < "$RULES" | tr -d ' ')"
  [ "$rc" -eq 3 ] && { printf '%s\n' "$body2$body1" | grep '^\[vdm\] ⚠'; exit 1; }
  exit 0
fi

if [ "$PART" = 2 ]; then
  out="$(body 2)"; out="${out%x*}"
  [ -n "$out" ] && printf '%s\n\n%s' "$header2" "$out"
  exit 0
fi
printf '%s\n\n' "$header"
render 1
exit 0
