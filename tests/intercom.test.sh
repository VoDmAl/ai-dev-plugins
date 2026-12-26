#!/bin/bash
# intercom.test.sh — the agent directory and identity resolution.
#
# Why this file exists. The one failure that matters in a mailbox is silent:
# a brief addressed to the wrong name creates a fresh inbox nobody reads, and
# the sender sees "staged" exactly as if it had landed. Every assertion here is
# about routing — does the name the user SAYS reach the agent they MEAN — plus
# the session-start hook that makes each repo declare those names.
#
# The rest of what intercom.sh does is in the parts beside this file,
# tests/intercom-<part>.test.sh; the fixture they share is tests/intercom-setup.sh.
#
# Run: bash tests/intercom.test.sh   (exit 0 = all pass)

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

mkrepo "$TMP/widget-clone" "git@example.com:acme/Widget.git"
mkrepo "$TMP/gadget"       "https://example.com/acme/gadget.git"
mkrepo "$TMP/widget-mirror" "https://github.com/acme/widget.git"   # same project, 2nd remote
mkdir -p "$TMP/notes-vault"                                         # non-git project

printf '\n[identity]\n'
cd "$TMP/widget-clone"
eq "identity = remote slug, lowercased, not the directory basename" "$(bash "$IC" identity)" "widget"
cd "$TMP/notes-vault"
eq "non-git dir falls back to basename identity" "$(bash "$IC" identity)" "notes-vault"

printf '\n[register — mechanical part]\n'
cd "$TMP/widget-clone"
out="$(bash "$IC" register 2>&1)"
says "register reports identity → inbox" "$out" "registered: widget →"
reg="$VDM_INTERCOM_ROOT/_registry/widget.json"
[ -f "$reg" ] && ok "registry entry written" || bad "registry entry missing at $reg"
eq "auto-alias: directory basename" "$(jq -r '.aliases | index("widget-clone") != null' "$reg")" "true"
eq "auto-alias: owner/repo" "$(jq -r '.aliases | index("acme/widget") != null' "$reg")" "true"
eq "remotes[] seeded with the primary" "$(jq -r '.remotes[0]' "$reg")" "git@example.com:acme/Widget.git"
eq "names empty before the human part" "$(jq -r '.names | length' "$reg")" "0"
out="$(bash "$IC" whoami)"
says "whoami flags INCOMPLETE" "$out" "INCOMPLETE"
says "whoami names what is missing" "$out" "missing: names, description"

printf '\n[session-start hook — incomplete]\n'
out="$(printf '{"session_id":"t","source":"startup"}' | bash "$HOOK")"
says "hook emits SessionStart context" "$out" '"hookEventName":"SessionStart"'
says "hook says registration is incomplete" "$out" "registration INCOMPLETE for \`widget\`"
says "hook names the reachable machine names" "$out" "widget-clone, acme/widget"
says "hook tells the assistant the register command" "$out" "/vdm:intercom register --name"
says "hook says ask once, never invent" "$out" "do not invent names"

printf '\n[register — human part]\n'
out="$(bash "$IC" register --name "Widget App" --name "wgt" --describe "The widget service (billing)" 2>&1)"
says "register accepts names + description" "$out" "names:       widget app, wgt"
eq "names stored lowercased, spaces kept" "$(jq -r '.names | join("|")' "$reg")" "widget app|wgt"
eq "description stored" "$(jq -r '.description' "$reg")" "The widget service (billing)"
eq "registration now complete" "$(bash "$IC" whoami | grep -c 'registration: ✓ complete')" "1"
out="$(bash "$IC" register 2>&1)"
eq "plain re-register keeps names" "$(jq -r '.names | length' "$reg")" "2"
eq "plain re-register keeps description" "$(jq -r '.description' "$reg")" "The widget service (billing)"

# Registration rides along on every session start, check and send — on each
# machine the store is synced to. Rewriting an unchanged entry only to move
# `.updated` made two machines edit the same file at once, and Syncthing kept
# the loser beside it as `<id>.sync-conflict-*.json`: ten such copies on
# 2026-10-01/02, each differing from its entry only in that stamp. The inode is
# the witness — a rewrite through mv replaces it, a skipped write cannot.
jq '.updated = "2000-01-01T00:00:00Z"' "$reg" > "$reg.tmp" && mv "$reg.tmp" "$reg"
ino="$(ls -i "$reg" | awk '{print $1}')"
bash "$IC" register >/dev/null 2>&1
eq "RED: a re-register with nothing new leaves the file alone" "$(ls -i "$reg" | awk '{print $1}')" "$ino"
eq "…and its updated stamp" "$(jq -r '.updated' "$reg")" "2000-01-01T00:00:00Z"
printf '{"session_id":"t","source":"startup"}' | bash "$HOOK" >/dev/null 2>&1
eq "RED: a session start with nothing new does not rewrite it either" "$(ls -i "$reg" | awk '{print $1}')" "$ino"
bash "$IC" register --describe "The widget service (billing), v2" >/dev/null 2>&1
if [ "$(jq -r '.updated' "$reg")" != "2000-01-01T00:00:00Z" ]; then ok "a real change still writes, with a fresh stamp"
else bad "a real change still writes, with a fresh stamp" "updated stayed 2000-01-01T00:00:00Z"; fi
bash "$IC" register --describe "The widget service (billing)" >/dev/null 2>&1

printf '\n[session-start hook — complete]\n'
out="$(printf '{"session_id":"t","source":"startup"}' | bash "$HOOK")"
says "hook states who you are" "$out" "You are \`widget\`"
says "RED: …and the machine it runs on — the transcript carries it to the other one" "$out" "You are \`widget\` on \`$machine\`"
says "hook lists the human names" "$out" "aka: widget app, wgt"
says_not "hook no longer nags" "$out" "INCOMPLETE"
cd "$HOME"
out="$(printf '{}' | bash "$HOOK")"
eq "hook is silent in \$HOME (not a project)" "$out" ""
cd "$TMP/widget-clone"
mkdir -p .claude && printf '{"intercom":{"identity-check":false}}\n' > .claude/vdm-plugins.json
out="$(printf '{}' | bash "$HOOK")"
eq "hook honours intercom.identity-check=false" "$out" ""
rm -rf .claude

printf '\n[resolve — every name the user might say]\n'
cd "$TMP/gadget"
for n in "widget" "Widget" "WIDGET-CLONE" "acme/widget" "Widget App" "widget-app" "widget_app" "  wgt  "; do
  eq "resolve '$n' → widget" "$(bash "$IC" resolve "$n" 2>/dev/null)" "widget"
done
bash "$IC" resolve "nonexistent" >/dev/null 2>&1; rc=$?
eq "unknown name → exit 2" "$rc" "2"
out="$(bash "$IC" resolve "widg" 2>&1)"
says "partial match suggests the agent" "$out" "Did you mean:"
says "suggestion line carries the identity" "$out" "• widget"
out="$(bash "$IC" resolve "billing" 2>&1)"
says "description words are searchable too" "$out" "• widget"
# A suggestion list that names everyone suggests nothing. The assertions above
# passed while the matcher returned the ENTIRE directory for every miss: a jq
# pipe rebound `.`, so one clause asked whether the input contains itself and
# was always true. Checking that the right agent APPEARS can never catch that.
# This input resembles nothing, so the only correct answer is silence.
out="$(bash "$IC" resolve "zzqq" 2>&1)"
says_not "a miss with nothing similar suggests nobody" "$out" "• widget"

printf '\n[send — routing by human name]\n'
out="$(bash "$IC" send "Widget App" hello --title "Hi" 2>&1)"; rc=$?
eq "send by human name succeeds" "$rc" "0"
[ -f "$VDM_INTERCOM_ROOT/widget/hello.md" ] && ok "message landed in the CANONICAL inbox" || bad "message not in widget/ inbox"
says "send reports the resolution" "$out" 'to: widget (resolved from "Widget App")'
eq "envelope to: is canonical" "$(grep '^to:' "$VDM_INTERCOM_ROOT/widget/hello.md")" "to: widget"
eq "envelope keeps what the user typed" "$(grep '^to_input:' "$VDM_INTERCOM_ROOT/widget/hello.md")" 'to_input: "Widget App"'
eq "sender auto-registered (gadget)" "$(test -f "$VDM_INTERCOM_ROOT/_registry/gadget.json" && echo yes)" "yes"

printf '\n[send — unknown target is a hard stop]\n'
out="$(bash "$IC" send "wdiget" typo 2>&1)"; rc=$?
eq "unknown target → exit 2" "$rc" "2"
says "refusal names the problem" "$out" 'no agent is registered as "wdiget"'
[ ! -d "$VDM_INTERCOM_ROOT/wdiget" ] && ok "no stray inbox created" || bad "stray inbox wdiget/ was created"
out="$(bash "$IC" send "widg" typo2 2>&1)"; rc=$?
says "refusal suggests the near match" "$out" "• widget"
out="$(bash "$IC" send "newcomer" first --first-contact 2>&1)"; rc=$?
eq "--first-contact creates the inbox" "$rc" "0"
[ -f "$VDM_INTERCOM_ROOT/newcomer/first.md" ] && ok "first-contact message staged" || bad "first-contact message missing"
says "first-contact is announced" "$out" "first contact"

printf '\n[names — one name routes to one agent]\n'
cd "$TMP/gadget"
out="$(bash "$IC" register --name wgt --describe "Gadget" 2>&1)"; rc=$?
eq "register refuses a name that routes elsewhere" "$rc" "1"
says "refusal says where it routes" "$out" 'already routes to `widget`'
eq "refused registration wrote nothing" "$(jq -r '.description // ""' "$VDM_INTERCOM_ROOT/_registry/gadget.json")" ""
out="$(bash "$IC" names add wgt 2>&1)"; rc=$?
eq "names add refuses too" "$rc" "1"
out="$(bash "$IC" names rm --for widget wgt 2>&1)"
says "names rm --for edits another agent" "$out" "names of widget: widget app"
out="$(bash "$IC" names add wgt gizmo 2>&1)"
says "name freed → add succeeds (insertion order kept)" "$out" "names of gadget: wgt, gizmo"
eq "resolve 'wgt' now → gadget" "$(bash "$IC" resolve wgt 2>/dev/null)" "gadget"
out="$(bash "$IC" names add --for nope x 2>&1)"; rc=$?
eq "names add --for unknown agent fails" "$rc" "1"

printf '\n[ambiguity — hand-crafted duplicate]\n'
jq '.names += ["gizmo"]' "$reg" > "$reg.tmp" && mv "$reg.tmp" "$reg"
bash "$IC" resolve gizmo >/dev/null 2>&1; rc=$?
eq "two agents claiming a name → exit 3" "$rc" "3"
out="$(bash "$IC" send gizmo dup 2>&1)"; rc=$?
eq "send to ambiguous name refused (exit 3)" "$rc" "3"
says "ambiguity lists both" "$out" "• gadget"
says "ambiguity lists both (2)" "$out" "• widget"
bash "$IC" names rm --for widget gizmo >/dev/null 2>&1
eq "after cleanup gizmo → gadget" "$(bash "$IC" resolve gizmo 2>/dev/null)" "gadget"

printf '\n[directory]\n'
out="$(bash "$IC" directory)"
says "directory counts registered agents" "$out" "2 agent(s)"
says "directory shows names + aliases" "$out" "• widget   aka: widget app, widget-clone, acme/widget"
says "directory shows description" "$out" "— The widget service (billing)"
says "directory flags pending mail" "$out" "[📬 1 pending]"
says "directory flags unnamed agents" "$out" "⚠ unnamed"
# The flag must mean what the legend under the listing says it means: no human
# NAME. It also fired on a missing description, and nobody noticed while both
# fields were empty together — the wrong condition kept giving the right answer.
# Naming an agent without describing it is what separates them.
bash "$IC" names add --for gadget "gizmo-named" >/dev/null 2>&1
out="$(bash "$IC" directory)"
line="$(printf '%s\n' "$out" | grep '• gadget')"
says "a named-but-undescribed agent still shows (no description)" "$line" "(no description)"
says_not "a named-but-undescribed agent is not called unnamed" "$line" "⚠ unnamed"
bash "$IC" names rm --for gadget "gizmo-named" >/dev/null 2>&1
out="$(bash "$IC" who)"
says "who is an alias of directory" "$out" "intercom directory"
says "directory lists orphan first-contact inboxes" "$out" "NO registered agent"
says "orphan inbox named with its pending count" "$out" "• newcomer   [1 pending]"

printf '\n[a sync-conflict copy of an entry is not a second agent]\n'
# Syncthing keeps the losing side of a concurrent edit as
# `<id>.sync-conflict-<date>-<time>-<device>.json` next to the entry. Read as an
# entry, the copy claims every name of the original, and each of those names
# turns ambiguous — measured 2026-10-03: `resolve vdm` and `resolve штаб` both
# exit 3 on the owner's store, and `directory` lists ten agents that are not
# there. Session files have been read this way since 2.34.0; entries were not.
conflict="$VDM_INTERCOM_ROOT/_registry/widget.sync-conflict-20261001-192610-ABCDEFG.json"
cp "$reg" "$conflict"
out="$(bash "$IC" resolve "Widget App" 2>&1)"; rc=$?
eq "RED: a name stays exact while a conflict copy lies beside the entry" "$rc" "0"
eq "…and routes to the entry" "$out" "widget"
out="$(bash "$IC" directory)"
says "RED: directory still counts the agents that exist" "$out" "2 agent(s)"
says_not "RED: …and does not list the copy as one" "$out" "sync-conflict"
out="$(bash "$IC" names add --for gadget "widget app" 2>&1)"; rc=$?
says "RED: a name held by the entry is refused as routing there, not as ambiguous" "$out" 'already routes to `widget`'
rm -f "$conflict"

printf '\n[roles — the directory keeps one, access-layer, and it has one holder]\n'
# docs/tasks/intercom-agent-roles, DL #2. The plugin finds the access layer by
# the role its entry declares, so neither an agent's name nor a path of one
# machine is written into code that ships. HQ and hand are not roles here: the
# access layer answers for them (`hq <project root>`), and a copy in the
# directory would be the same fact in a second place.
gadget_reg="$VDM_INTERCOM_ROOT/_registry/gadget.json"
cd "$TMP/widget-clone"
bash "$IC" role access-layer >/dev/null 2>&1; rc=$?
eq "RED: nobody declares the role yet → exit 2" "$rc" "2"
out="$(bash "$IC" register --role access-layer 2>&1)"; rc=$?
eq "RED: register --role declares it" "$rc" "0"
eq "…stored in roles[]" "$(jq -r '(.roles // []) | join(",")' "$reg")" "access-layer"
eq "RED: role → the one holder" "$(bash "$IC" role access-layer 2>/dev/null)" "widget"
eq "RED: role --path → its checkout on this machine" "$(bash "$IC" role access-layer --path 2>/dev/null)" "$(jq -r '.paths[0]' "$reg")"
bash "$IC" register >/dev/null 2>&1
eq "a plain re-register keeps the role" "$(jq -r '(.roles // []) | join(",")' "$reg")" "access-layer"
says "RED: directory shows the role on its holder's line" "$(bash "$IC" directory | grep '• widget')" "role: access-layer"
says "RED: whoami names it" "$(bash "$IC" whoami)" "roles:        access-layer"
cp "$reg" "$conflict"
eq "RED: a sync-conflict copy of the holder is not a second holder" "$(bash "$IC" role access-layer 2>/dev/null)" "widget"
rm -f "$conflict"

cd "$TMP/gadget"
out="$(bash "$IC" roles add access-layer 2>&1)"; rc=$?
eq "RED: a second holder is refused" "$rc" "1"
says "…naming the holder" "$out" 'already held by `widget`'
eq "…and nothing is written" "$(jq -r '(.roles // []) | length' "$gadget_reg")" "0"
bash "$IC" register --role access-layer >/dev/null 2>&1; rc=$?
eq "RED: …by register --role as well" "$rc" "1"
out="$(bash "$IC" roles add hq 2>&1)"; rc=$?
eq "RED: a role the directory does not keep is refused" "$rc" "1"
says "…saying which one it keeps" "$out" "it keeps one: access-layer"
says "…and who answers for HQ and hand" "$out" "hq <project root>"
bash "$IC" register --role hq --describe "should not land" >/dev/null 2>&1; rc=$?
eq "RED: register --role hq is refused" "$rc" "1"
eq "…before anything is written" "$(jq -r '.description // ""' "$gadget_reg")" ""
bash "$IC" role hq >/dev/null 2>&1; rc=$?
eq "RED: asking for a role the directory does not keep → exit 1" "$rc" "1"
out="$(bash "$IC" roles rm --for widget access-layer 2>&1)"
says "RED: roles rm --for drops it" "$out" "roles of widget: (none)"
bash "$IC" roles add access-layer >/dev/null 2>&1
eq "RED: the freed role can be taken" "$(bash "$IC" role access-layer 2>/dev/null)" "gadget"
cp "$gadget_reg" "$TMP/gadget.json.bak"
jq --arg p "$TMP/no-such-checkout" '.paths = [$p]' "$gadget_reg" > "$gadget_reg.tmp" && mv "$gadget_reg.tmp" "$gadget_reg"
out="$(bash "$IC" role access-layer --path 2>&1)"; rc=$?
eq "RED: a holder with no checkout on this machine → exit 1" "$rc" "1"
says "…said as such" "$out" "none of its checkouts is on this machine"
mv "$TMP/gadget.json.bak" "$gadget_reg"
# The harness clones a plugin's repository for itself (…/plugins/marketplaces/<name>),
# and a session or hook run there puts that copy in the registry — first, in this
# repository's own entry (vdx, 2026-10-27). Nobody works in it.
mkdir -p "$TMP/claude/plugins/marketplaces/gadget"
cp "$gadget_reg" "$TMP/gadget.json.bak"
jq --arg m "$TMP/claude/plugins/marketplaces/gadget" '.paths = [$m] + .paths' "$gadget_reg" > "$gadget_reg.tmp" && mv "$gadget_reg.tmp" "$gadget_reg"
eq "RED: role --path passes over the harness's copy of a plugin repository, listed first" \
  "$(bash "$IC" role access-layer --path 2>/dev/null)" "$(jq -r '.paths[1]' "$gadget_reg")"
mv "$TMP/gadget.json.bak" "$gadget_reg"
jq '.roles = ["access-layer"]' "$reg" > "$reg.tmp" && mv "$reg.tmp" "$reg"   # a hand-made second holder
out="$(bash "$IC" role access-layer 2>&1)"; rc=$?
eq "RED: two holders → exit 3" "$rc" "3"
says "…both named" "$out" "gadget"
says "…both named (2)" "$out" "widget"
jq 'del(.roles)' "$reg" > "$reg.tmp" && mv "$reg.tmp" "$reg"
bash "$IC" roles rm access-layer >/dev/null 2>&1
eq "the fixture leaves no holder behind" "$(bash "$IC" role access-layer 2>/dev/null)" ""

printf '\n[second remote — mirror vs collision]\n'
cd "$TMP/widget-mirror"
out="$(bash "$IC" register 2>&1)"
says "unconfirmed second remote warns" "$out" "registered under a different remote"
eq "primary remote is NOT overwritten" "$(jq -r '.remote' "$reg")" "git@example.com:acme/Widget.git"
eq "unconfirmed remote not added to remotes[]" "$(jq -r '.remotes | length' "$reg")" "1"
out="$(printf '{}' | bash "$HOOK")"
says "hook surfaces the mismatch" "$out" "Remote mismatch"
says "hook offers --same-project" "$out" "register --same-project"
out="$(bash "$IC" register --same-project 2>&1)"
says_not "--same-project silences the warning" "$out" "different remote"
eq "confirmed remote added to remotes[]" "$(jq -r '.remotes | index("https://github.com/acme/widget.git") != null' "$reg")" "true"
out="$(bash "$IC" register 2>&1)"
says_not "subsequent registers stay quiet" "$out" "different remote"
out="$(printf '{}' | bash "$HOOK")"
says_not "hook no longer reports a mismatch" "$out" "Remote mismatch"

printf '\n[non-git project]\n'
cd "$TMP/notes-vault"
out="$(bash "$IC" register --name "vault" --describe "Notes" 2>&1)"
eq "non-git project registers under its basename" "$(jq -r '.identity' "$VDM_INTERCOM_ROOT/_registry/notes-vault.json")" "notes-vault"
eq "non-git remote is null, no remotes[]" "$(jq -r '.remotes | length' "$VDM_INTERCOM_ROOT/_registry/notes-vault.json")" "0"
out="$(printf '{}' | bash "$HOOK")"
says "hook works without git" "$out" "You are \`notes-vault\`"

printf '\n[send --to — the negative scenario, closed at the moment of confirmation]\n'
cd "$TMP/gadget"
out="$(bash "$IC" send "the widget people" howdy --title "Hi" 2>&1)"; rc=$?
eq "unknown hint is still refused" "$rc" "2"
says "refusal names the exact next command" "$out" "intercom send 'the widget people' howdy --to <identity>"
says "refusal says the hint will be recorded" "$out" 'records "the widget people" as that agent'
says "refusal says never guess" "$out" "never guess a recipient"
out="$(bash "$IC" send "the widget people" howdy --to widget 2>&1)"; rc=$?
eq "--to delivers" "$rc" "0"
[ -f "$VDM_INTERCOM_ROOT/widget/howdy.md" ] && ok "message landed in the chosen agent's inbox" || bad "howdy.md not in widget/"
eq "envelope to: is the chosen identity" "$(grep '^to:' "$VDM_INTERCOM_ROOT/widget/howdy.md")" "to: widget"
eq "envelope to_input: keeps the hint" "$(grep '^to_input:' "$VDM_INTERCOM_ROOT/widget/howdy.md")" 'to_input: "the widget people"'
says "hint recorded as the agent's name" "$out" 'recorded "the widget people" as a name of `widget`'
eq "next time the hint resolves directly" "$(bash "$IC" resolve "The Widget People" 2>/dev/null)" "widget"
out="$(bash "$IC" send gizmo hey2 --to widget 2>&1)"; rc=$?
eq "--to overrides a hint that routes elsewhere" "$rc" "0"
says "…but warns and does not touch the directory" "$out" 'currently routes to `gadget`, not `widget` — delivered as told, name NOT recorded'
eq "gizmo still routes to gadget" "$(bash "$IC" resolve gizmo 2>/dev/null)" "gadget"
out="$(bash "$IC" send foo bar --to nobody 2>&1)"; rc=$?
eq "--to must itself resolve" "$rc" "1"
[ ! -f "$VDM_INTERCOM_ROOT/nobody/bar.md" ] && ok "nothing sent when --to is unknown" || bad "stray message for unknown --to"
out="$(bash "$IC" send "widget app" hey3 --to widget 2>&1)"
says_not "hint that already routes there is not re-recorded" "$out" "recorded"
# A reader that stops early (`| head -2`) used to kill the script at its next
# line of output — the letter written, the name not yet recorded.
for m in dfl ign; do
  cut_short "$m" bash "$IC" send "widget folk $m" "hey5-$m" --to widget
  eq "RED: --to records the hint even when the output is cut short ($m)" \
    "$(bash "$IC" resolve "widget folk $m" 2>/dev/null)" "widget"
done

printf '\n[claim — an unclaimed inbox addressed to one of my names]\n'
cd "$TMP/widget-clone"
out="$(printf '{}' | bash "$HOOK")"
says_not "hook is silent about orphans that match none of my names" "$out" "Unclaimed inbox"
bash "$IC" names add newcomer >/dev/null 2>&1
out="$(printf '{}' | bash "$HOOK")"
says "hook flags the unclaimed inbox once the name matches" "$out" "Unclaimed inbox \`newcomer\` (1 message(s))"
says "hook offers claim" "$out" "/vdm:intercom claim newcomer"
out="$(bash "$IC" check)"
says "check flags it too" "$out" "unclaimed inbox \`newcomer\`"
out="$(bash "$IC" whoami)"
says "whoami flags it too" "$out" "unclaimed inbox \`newcomer\`"
out="$(bash "$IC" claim newcomer 2>&1)"; rc=$?
eq "claim succeeds" "$rc" "0"
says "claim reports the move" "$out" "claimed inbox \`newcomer\` → \`widget\` (1 message(s) moved"
[ -f "$VDM_INTERCOM_ROOT/widget/first.md" ] && ok "message moved home" || bad "first.md not in widget/"
[ ! -d "$VDM_INTERCOM_ROOT/newcomer" ] && ok "orphan directory removed" || bad "newcomer/ still exists"
eq "envelope to: rewritten to the canonical identity" "$(grep '^to:' "$VDM_INTERCOM_ROOT/widget/first.md")" "to: widget"
eq "to_input kept as the trace" "$(grep '^to_input:' "$VDM_INTERCOM_ROOT/widget/first.md")" 'to_input: "newcomer"'
out="$(bash "$IC" directory)"
says_not "directory no longer lists the orphan" "$out" "NO registered agent"
out="$(printf '{}' | bash "$HOOK")"
says_not "hook is quiet again" "$out" "Unclaimed inbox"
out="$(bash "$IC" claim gadget 2>&1)"; rc=$?
eq "claiming a registered agent's inbox is refused" "$rc" "1"
says "…and says why" "$out" "belongs to a registered agent"
bash "$IC" send stranger s1 --first-contact >/dev/null 2>&1
out="$(bash "$IC" claim stranger 2>&1)"; rc=$?
eq "orphan matching none of my names is refused" "$rc" "1"
says "…with the --force hint" "$out" "intercom claim stranger --force"
out="$(bash "$IC" claim stranger --force 2>&1)"; rc=$?
eq "--force claims it anyway" "$rc" "0"
eq "forced claim records the name" "$(bash "$IC" resolve stranger 2>/dev/null)" "widget"

printf '\n[check still registers]\n'
cd "$TMP/widget-clone"
out="$(bash "$IC" check)"
says "check lists the pending briefs" "$out" "pending message(s) for \`widget\`"

# Field case, product 2026-09-25: the user had been handed a commit, a push, an
# MR and a Jira comment; a mail reminder arrived and the session switched to the
# mail, and the user's steps scrolled away. A mid-session nudge says the mail
# waits behind them. The reminder is opt-in, so it is switched on here.
mkdir -p "$TMP/widget-clone/.claude"
printf '{"intercom": {"enabled": true, "mode": "conditional"}}\n' > "$TMP/widget-clone/.claude/vdm-plugins.json"
out="$(printf '{}' | bash "$(dirname "$IC")/intercom-reminder.sh" 2>&1)"
says "the opt-in reminder fires on a non-empty inbox" "$out" "pending message(s)"
says "…and puts the user's pending steps before the mail" "$out" "the user's pending steps come first"
out="$(printf '{}' | VDX_FOCUSED=1 bash "$(dirname "$IC")/intercom-reminder.sh" 2>&1)"
eq "RED: a focused session gets no reminder, switched on or not" "$out" ""
rm -f "$TMP/widget-clone/.claude/vdm-plugins.json"

printf '\n[$HOME is not a project — and its basename is somebody'"'"'s name]\n'
# Field report (executor, 2026-09-10): the SessionStart hook has always
# skipped $HOME and /, but `send` / `check` / `claim` register from wherever the
# shell sits and had no such guard. On the reporting machine `basename $HOME` is
# `vdm` — a registered NAME of ai-dev-plugins — so one send from the home
# directory would have created a second entry claiming it and made routing to
# the plugin repo ambiguous. Fixture mirrors that exactly: a home directory
# whose basename is `wgt`, already a name of `widget`.
FAKEHOME="$TMP/wgt"; mkdir -p "$FAKEHOME"
# Whoever owns `wgt` by now — earlier assertions move it between agents on
# purpose. The claim under test is that it does not MOVE here, not who holds it.
WGT_OWNER="$(bash "$IC" resolve wgt)"

out="$(cd "$FAKEHOME" && HOME="$FAKEHOME" bash "$IC" identity)"
eq "identity from \$HOME is the machine, not the home basename" "$out" "$machine"
says_not "identity from \$HOME is not the colliding basename" "$out" "wgt"

( cd "$FAKEHOME" && HOME="$FAKEHOME" bash "$IC" send widget probe-from-home --title t ) >/dev/null 2>&1
[ -f "$VDM_INTERCOM_ROOT/_registry/wgt.json" ] \
  && bad "send from \$HOME does not register the home basename" "wgt.json was created" \
  || ok "send from \$HOME does not register the home basename"
eq "the name it would have hijacked still routes" "$(bash "$IC" resolve wgt)" "$WGT_OWNER"
eq "the machine entry carries no basename alias" \
  "$(jq -r '[.aliases[] | select(. == "wgt")] | length' "$VDM_INTERCOM_ROOT/_registry/$machine.json" 2>/dev/null)" "0"

printf '\n[implicit registration needs more than a cwd basename]\n'
# `check` and `send` ride along on registration — the natural "I exist" moment —
# but they run from whatever directory the shell is in. That is how a directory
# named after a version, or a browser profile, becomes an agent.
GHOSTDIR="$TMP/0.2.42"; mkdir -p "$GHOSTDIR"
( cd "$GHOSTDIR" && bash "$IC" check ) >/dev/null 2>&1
[ -f "$VDM_INTERCOM_ROOT/_registry/0.2.42.json" ] \
  && bad "check from a non-project cwd registers nothing" "0.2.42.json was created" \
  || ok "check from a non-project cwd registers nothing"

# The escape hatch has to stay open: a real non-git project says so explicitly.
out="$(cd "$TMP/notes-vault" && bash "$IC" register 2>&1)"
says "explicit register still works for a non-git project" "$out" "registered: notes-vault →"

# Field report (vdx, 2026-09-28): a session opened in an empty scratch directory
# became an agent — the SessionStart hook registered without --implicit. And
# registering alone was not the whole hole: with no entry, the hook then asked
# the assistant to COMPLETE the registration before any work, so the assistant
# would have written the entry itself. A directory that has nothing but its
# name, and that nobody registered, gets no word from the hook at all.
SCRATCH="$TMP/aitest"; mkdir -p "$SCRATCH"
out="$(cd "$SCRATCH" && printf '{}' | bash "$HOOK" 2>&1)"
[ -f "$VDM_INTERCOM_ROOT/_registry/aitest.json" ] \
  && bad "session start in a bare directory registers nothing" "aitest.json was created" \
  || ok "session start in a bare directory registers nothing"
eq "…and does not ask the assistant to complete a registration" "$out" ""
out="$(cd "$TMP/notes-vault" && printf '{}' | bash "$HOOK" 2>&1)"
says "a non-git project registered on purpose is still greeted" "$out" "You are \`notes-vault\`"
# The guard is the default, not a flag a caller must remember: the hook forgot
# it, and that was the whole bug. A caller that passes nothing is guarded.
( cd "$SCRATCH" && . "$(dirname "$IC")/intercom-common.sh" && intercom_register ) >/dev/null 2>&1
[ -f "$VDM_INTERCOM_ROOT/_registry/aitest.json" ] \
  && bad "intercom_register with no flag is implicit — a bare directory is not registered" "aitest.json was created" \
  || ok "intercom_register with no flag is implicit — a bare directory is not registered"

printf '\n[a sender that is only a directory name cannot be answered — send refuses]\n'
# Field case (echelon, 2026-09-29/30): two letters went out with `from: letters`
# — `send` was run from a directory named `letters` outside the echelon checkout,
# and the identity fell back to the directory's name. No agent answers to it, so
# `reply` to either letter had nowhere to go. The recipient side of the envelope
# was a hard stop since the directory existed; the sender side was not.
LETTERSDIR="$TMP/letters"; mkdir -p "$LETTERSDIR"
printf 'A body.\n' > "$TMP/sender-body.md"
out="$(cd "$LETTERSDIR" && bash "$IC" send widget from-a-bare-dir --body "$TMP/sender-body.md" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ]; then ok "send from an unregistered bare directory refuses"; else bad "send from an unregistered bare directory refuses" "rc=$rc"; fi
[ ! -e "$VDM_INTERCOM_ROOT/widget/from-a-bare-dir.md" ] && ok "…and writes no letter" || bad "…and writes no letter" "a letter from \`letters\` was delivered"
says "…naming the directory it would have signed with" "$out" "would be signed \`letters\`"
says "…and the way out: the project's checkout, or register" "$out" "intercom register"
out="$(cd "$TMP/notes-vault" && bash "$IC" send widget from-a-registered-vault --body "$TMP/sender-body.md" 2>&1)"; rc=$?
eq "a non-git project registered on purpose still sends" "$rc" "0"
eq "…signed with its own identity" "$(grep '^from:' "$VDM_INTERCOM_ROOT/widget/from-a-registered-vault.md" 2>/dev/null)" "from: notes-vault"

printf '\n[an identity that is already a name is refused]\n'
# Worse than a name clash, because intercom_resolve_target answers from
# <registry>/<input>.json before it looks at names: the new entry does not tie,
# it WINS, and silently takes over routing that used to work.
COLLIDE="$TMP/wgt-project/wgt"; mkdir -p "$COLLIDE"
out="$(cd "$COLLIDE" && bash "$IC" register 2>&1)"; rc=$?
eq "register refuses when the identity is another agent's name" "$rc" "1"
says "the refusal names the agent that owns it" "$out" "already a NAME of \`$WGT_OWNER\`"
says "the refusal says what would break" "$out" "would hijack"
[ -f "$VDM_INTERCOM_ROOT/_registry/wgt.json" ] \
  && bad "the refused registration wrote nothing" "wgt.json was created" \
  || ok "the refused registration wrote nothing"
eq "routing survives the refusal" "$(bash "$IC" resolve wgt)" "$WGT_OWNER"

printf '\n[suggestions stay narrow once there is more than one agent]\n'
# Repeated here rather than beside the first resolve block on purpose: up there
# only one agent existed, so "the list excludes the others" was true whatever
# the matcher did. An assertion that cannot fail is worse than none — it reports
# coverage that is not there.
nagents=$(ls -1 "$VDM_INTERCOM_ROOT/_registry/"*.json 2>/dev/null | grep -c .)
[ "$nagents" -ge 2 ] \
  && ok "fixture: at least two agents registered ($nagents)" \
  || bad "fixture: at least two agents registered" "only $nagents — the assertions below cannot fail"
out="$(bash "$IC" resolve "widg" 2>&1)"
says "near miss still finds the right agent" "$out" "• widget"
says_not "near miss does not list the unrelated one" "$out" "• gadget"
out="$(bash "$IC" resolve "qqzz" 2>&1)"
says_not "a total miss lists nobody (1/2)" "$out" "• widget"
says_not "a total miss lists nobody (2/2)" "$out" "• gadget"

printf '\n[describe --for]\n'
# A description is normally what an agent says about itself. But a directory of a
# dozen agents cannot be completed that way without opening a session in each of
# a dozen repositories, and until it is completed the listing cannot tell an
# unfinished onboarding from an accidental entry.
out="$(bash "$IC" describe --for gadget "The gadget service" 2>&1)"; rc=$?
eq "describe --for succeeds" "$rc" "0"
eq "description landed on the named agent" \
  "$(jq -r '.description' "$VDM_INTERCOM_ROOT/_registry/gadget.json")" "The gadget service"
out="$(bash "$IC" directory)"
says "the described agent shows its description" "$out" "— The gadget service"
out="$(bash "$IC" describe --for nosuchagent "x" 2>&1)"; rc=$?
eq "describe refuses an unknown agent" "$rc" "1"
says "the refusal names the agent" "$out" 'no registered agent `nosuchagent`'
out="$(bash "$IC" describe --for gadget "" 2>&1)"; rc=$?
eq "describe refuses empty text" "$rc" "1"
eq "the refused describe left the old text" \
  "$(jq -r '.description' "$VDM_INTERCOM_ROOT/_registry/gadget.json")" "The gadget service"

printf '\n[unregister — one entry, never a sweep]\n'
# Removing an entry that turns out to be real is not recoverable from the listing
# it vanished from: the next sender gets "no agent is registered as …", which
# reads as their own typo rather than as a deletion. A human name is the strong
# signal of alive — names exist only because somebody said them.
mkdir -p "$TMP/junkdir"
( cd "$TMP/junkdir" && bash "$IC" register ) >/dev/null 2>&1
[ -f "$VDM_INTERCOM_ROOT/_registry/junkdir.json" ] \
  && ok "fixture: an unnamed entry exists to remove" \
  || bad "fixture: an unnamed entry exists to remove" "junkdir.json missing"

out="$(bash "$IC" unregister widget 2>&1)"; rc=$?
eq "unregister refuses an agent that has names" "$rc" "1"
says "the refusal lists the names in use" "$out" "addressed by name"
[ -f "$VDM_INTERCOM_ROOT/_registry/widget.json" ] \
  && ok "the refused unregister removed nothing" \
  || bad "the refused unregister removed nothing" "widget.json is gone"
eq "routing to the refused agent is intact" "$(bash "$IC" resolve "widget app")" "widget"

out="$(bash "$IC" unregister junkdir 2>&1)"; rc=$?
eq "unregister removes an unnamed entry" "$rc" "0"
says "removal is reported" "$out" "removed \`junkdir\`"
[ -f "$VDM_INTERCOM_ROOT/_registry/junkdir.json" ] \
  && bad "the entry is gone from the registry" "junkdir.json survived" \
  || ok "the entry is gone from the registry"
out="$(bash "$IC" unregister junkdir 2>&1)"; rc=$?
eq "unregistering twice is an error, not a silent no-op" "$rc" "1"
says "the second attempt says there is nothing to remove" "$out" "nothing to remove"

# --force is for the case the user named something by mistake themselves.
bash "$IC" names add --for gadget "throwaway-name" >/dev/null 2>&1
out="$(bash "$IC" unregister gadget --force 2>&1)"; rc=$?
eq "--force removes a named entry" "$rc" "0"
[ -f "$VDM_INTERCOM_ROOT/_registry/gadget.json" ] \
  && bad "--force actually removed it" "gadget.json survived" \
  || ok "--force actually removed it"

printf '\n[a brief filed into a crystal but never archived]\n'
# Archiving a consumed brief is a separate gesture with nothing comparing it to
# anything, so a brief can be worked to completion — code shipped, reply sent —
# and still read as pending to every later session. Observed 2026-09-11 on
# `intercom-home-guard-missing`, found only by a manual sweep at the end.
#
# The join key is the envelope `slug:`, NOT the filename: a brief is routinely
# renamed on its way into references/ (this repo holds two different briefs both
# called intercom-brief-executor.md). The fixture renames on purpose.
cd "$TMP/widget-clone" || exit 1
mkdir -p docs/tasks/probe-crystal/references
{ printf -- '---\nintercom: v1\nfrom: someone\nto: widget\nslug: hello\nstatus: pending\n---\n\n# filed copy\n'; } \
  > docs/tasks/probe-crystal/references/renamed-on-the-way-in.md
out="$(printf '{"session_id":"t","source":"startup"}' | bash "$HOOK")"
says "a filed-but-pending brief is named" "$out" "hello\` is still in your inbox"
says "the notice points at where it is filed" "$out" "renamed-on-the-way-in.md"
says "the notice gives the command that closes it" "$out" "pickup hello"

# A reference that is not an intercom brief must not be scanned for slugs — the
# tree is full of other references, and a stray `slug:` line in one of them
# would accuse a message nobody filed.
mkdir -p docs/tasks/probe-crystal2/references
printf -- '---\nslug: hello\n---\n\nnot an intercom brief\n' \
  > docs/tasks/probe-crystal2/references/plain-note.md
rm -f docs/tasks/probe-crystal/references/renamed-on-the-way-in.md
out="$(printf '{"session_id":"t","source":"startup"}' | bash "$HOOK")"
says_not "a non-brief reference does not trigger the notice" "$out" "still in your inbox"

# And the signal must extinguish itself: once the message is gone, so is the line.
printf -- '---\nintercom: v1\nslug: hello\n---\n' > docs/tasks/probe-crystal/references/again.md
mv "$VDM_INTERCOM_ROOT/widget/hello.md" "$VDM_INTERCOM_ROOT/widget/_done/hello.md" 2>/dev/null \
  || { mkdir -p "$VDM_INTERCOM_ROOT/widget/_done"; mv "$VDM_INTERCOM_ROOT/widget/hello.md" "$VDM_INTERCOM_ROOT/widget/_done/"; }
out="$(printf '{"session_id":"t","source":"startup"}' | bash "$HOOK")"
says_not "archiving the message silences the notice" "$out" "still in your inbox"
rm -rf docs/tasks/probe-crystal docs/tasks/probe-crystal2

ic_done
