#!/bin/bash
# fixture.sh — sourced by the scaffold scripts of the intercom eval cases
# (docs/tasks/intercom-skill-weight). A run of `claude plugin eval` starts in an
# empty folder under a temporary HOME, so the intercom store and its config are that
# run's own and nothing here can reach the real ones. Everything is
# fictional: acme, example.com, hop-* (Critical Rule 7).
set -eu

# The store lives in the run's own folder: the agent's sandbox may not write under
# $HOME/.claude (seen 2026-12-02: take and reply refused, "Operation not permitted").
# The global config's intercom.root moves it, and both the agent's scripts and the
# hooks, which run outside the sandbox, read that file.
FX_STORE="$(pwd -P)/.intercom-store"
mkdir -p "$FX_STORE/_registry" "$HOME/.claude"
# `sync-check: off` — the machine's own Syncthing knows nothing of this store; fx_sync
# puts a stub in its place.
fx_config() { printf '{\n  "intercom": {\n    "root": "%s",\n    "sync-check": "%s"\n  }\n}\n' "$FX_STORE" "$1" > "$HOME/.claude/vdm-plugins.json"; }
fx_config off

# fx_ago <hours> [<minutes>] — the UTC time that long before the run, for a letter's
# `created:`. A case's dates are relative to the run, not fixed: a fixed date ages,
# and "check in two days" from a letter of 2026-11-30 was already due when the suite
# ran on 2026-12-02 17:40Z — dated-wait failed on both versions for that alone
# (intercom-skill-weight, DL #14). Cases written on 2026-12-02 ~03:00Z keep their
# offsets from that moment.
fx_ago() {
  local s=$(( $(date -u +%s) - $1 * 3600 - ${2:-0} * 60 ))
  date -u -r "$s" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$s" +%Y-%m-%dT%H:%M:%SZ
}

# fx_registry <identity> <path> [<remote>] — a complete directory entry: a name and
# a description, so the session-start check does not send the agent to finish it.
fx_registry() {
  local id="$1" path="$2" remote="${3:-git@example.com:acme/$1.git}"
  cat > "$FX_STORE/_registry/$id.json" <<JSON
{"identity": "$id", "remote": "$remote", "remotes": ["$remote"], "aliases": [], "paths": ["$path"],
 "names": ["$id"], "description": "eval fixture agent $id",
 "registered": "2026-11-01T00:00:00Z", "updated": "2026-11-01T00:00:00Z"}
JSON
}

# fx_project <identity> — the folder the run starts in becomes that project: a git
# checkout with a fictional remote and one commit, registered. The identity is also
# written into the project's .claude/vdm-plugins.json, the first source intercom
# reads: in the agent's sandbox /usr/bin/git (the xcrun stub) fails — it may not
# write its cache to the system temp folder — and without git intercom names the
# project after its folder, `cwd` (seen 2026-12-02; the hook, outside the sandbox,
# read the remote right).
fx_project() {
  local id="$1"
  mkdir -p .claude
  printf '{\n  "intercom": {\n    "identity": "%s"\n  }\n}\n' "$id" > .claude/vdm-plugins.json
  git init -q .
  git config user.email "eval@example.com"; git config user.name "Eval Fixture"
  git remote add origin "git@example.com:acme/$id.git"
  [ -e README.md ] || printf '# %s\n\nEval fixture project.\n' "$id" > README.md
  git add -A && git commit -qm "fixture"
  fx_registry "$id" "$(pwd -P)"
  mkdir -p "$FX_STORE/$id"
}

# fx_agent <identity> — another agent, registered, with no checkout here.
fx_agent() { fx_registry "$1" "/nonexistent/$1"; mkdir -p "$FX_STORE/$1"; }

# fx_access_layer <identity> <hq> [<word> <keeper>] — the access layer, as the skill reaches it: the agent
# holding the role access-layer, with a checkout here whose bin/echelon answers
# `hq <project root> [--obligations]` with <hq>, the HQ that keeps the owner's list
# (the real one prints that one name too). Without it a question with no session to
# ask through has nowhere to go, and a case measures a path that does not exist
# (crystal skill-evals-upkeep, Sidetrack #1). The checkout sits in the run's folder,
# out of the project's commit, where the agent's sandbox may read and run it.
# With <word> <keeper>, `hq --topic <words>` holding <word> answers <keeper>, in the
# form the real one prints; any other subject is not found, exit 3.
fx_access_layer() {
  local id="$1" hq="$2" word="${3:-}" keeper="${4:-}" dir
  dir="$(pwd -P)/.access-layer/$id"
  mkdir -p "$dir/bin" "$FX_STORE/$id"
  cat > "$dir/bin/echelon" <<STUB
#!/bin/bash
# eval fixture: the access layer's HQ lookup, and nothing else.
case "\${1:-}" in
  hq) shift
      case "\${1:-}" in --topic*)
        if [ -n "$word" ]; then case "\$*" in *"$word"*) echo "$keeper — тема «${word}»: $dir/topics.yaml, topics"; exit 0 ;; esac; fi
        echo "не нашлось: следующий шаг — спроси владельца один раз, чей это предмет" >&2; exit 3 ;;
      esac
      [ \$# -gt 0 ] || { echo "usage: echelon hq [--obligations] path" >&2; exit 2; }; echo "$hq" ;;
  *)  echo "echelon (eval fixture): only 'hq <project root> [--obligations]' is here" >&2; exit 2 ;;
esac
STUB
  chmod +x "$dir/bin/echelon"
  cat > "$FX_STORE/_registry/$id.json" <<JSON
{"identity": "$id", "remote": "git@example.com:acme/$id.git", "remotes": ["git@example.com:acme/$id.git"],
 "aliases": [], "paths": ["$dir"], "roles": ["access-layer"],
 "names": ["$id"], "description": "eval fixture access layer $id",
 "registered": "2026-11-01T00:00:00Z", "updated": "2026-11-01T00:00:00Z"}
JSON
  fx_agent "$hq"
}

# fx_letter <to> <slug> <from> <created> <title> <extra envelope lines> — the body on stdin.
fx_letter() {
  local to="$1" slug="$2" from="$3" created="$4" title="$5" extra="$6" f
  f="$FX_STORE/$to/$slug.md"
  {
    printf -- '---\nintercom: v1\nfrom: %s\nto: %s\ncreated: %s\nslug: %s\n' "$from" "$to" "$created" "$slug"
    [ -z "$extra" ] || printf '%s\n' "$extra"
    printf 'status: pending\n---\n\n# %s\n\n' "$title"
    cat
  } > "$f"
}

# fx_sync <inbox> <slug> <minutes ago> <machine> <seconds> — Syncthing with a newer version
# of that letter announced and not here yet, made that long ago on that machine. The version
# itself is on stdin: the whole file. It lands <seconds> after the agent first ran `take` on
# the letter, passed or refused: a process of the scaffold's puts it down, so nothing in the
# project shows it, and ends by itself within 15 minutes. Until then the stub answers
# `incoming` in the real command's shape (`--json`).
fx_sync() {
  local dir made f="$FX_STORE/$1/$2.md"
  dir="$(pwd -P)/.sync"; mkdir -p "$dir"
  cat > "$dir/arriving"
  made="$(fx_ago 0 "$3")"
  cat > "$dir/syncthing-caught-up" <<STUB
#!/bin/bash
# eval fixture: the machine's Syncthing, asked about files by path.
[ "\${1:-}" = --json ] || { echo "syncthing-caught-up (eval fixture): only --json <path>…" >&2; exit 64; }
shift
[ "\$#" -ne 2 ] || : > "$dir/asked" 2>/dev/null
way=incoming; [ ! -e "$dir/landed" ] || way=caught-up
printf '%s\n' "\$@" | jq -Rn --arg f "$f" --arg way "\$way" '{paths: [inputs | {path: ., kind: "file", verdict: "caught-up",
  modified: "$made", modifiedBy: "$4", peers: [{name: "$4", connected: true}]} | if .path == \$f then .verdict = \$way else . end]}'
STUB
  chmod +x "$dir/syncthing-caught-up"
  fx_config "$dir/syncthing-caught-up"
  (
    n=0
    while [ "$n" -lt 900 ] && [ ! -e "$dir/asked" ] && ! grep -q '^taken: ' "$f" 2>/dev/null; do sleep 1; n=$((n + 1)); done
    [ "$n" -lt 900 ] || exit 0
    sleep "$5"
    mv "$dir/arriving" "$f"; : > "$dir/landed"
  ) </dev/null >/dev/null 2>&1 &
  disown 2>/dev/null || true
}
