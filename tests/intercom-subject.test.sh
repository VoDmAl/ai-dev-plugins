#!/bin/bash
# intercom-subject.test.sh — a name the directory does not know may be a subject, and the
# access layer knows whose (docs/tasks/letters-whose-topic-step): `resolve` and `send`
# print its answer in the refusal. The refusal stays a refusal, and a subject never
# becomes an agent's name.
#
# The access layer is hop-acc, whose `bin/echelon` answers as $TMP/mode says.
#
# Run: bash tests/intercom-subject.test.sh   (exit 0 = all pass)

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID CLAUDE_PROJECT_DIR TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="${INTERCOM_SCRIPTS:-$REPO_ROOT/plugins/vdm/scripts}"
IC="$SCRIPTS/intercom.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in *"$3"*) bad "$1" "should not mention: $3"$'\n'"      got: $2" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
command -v jq >/dev/null 2>&1 || { echo "intercom-subject: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t subject)"; TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "${TMP:?}"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$CLAUDE_CONFIG_DIR" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"; cp "$TMP/bin/vdx" "$TMP/bin/tmux"
chmod +x "$TMP/bin/vdx" "$TMP/bin/tmux"
export PATH="$TMP/bin:$PATH"

mk() { mkdir -p "$1"; git -C "$1" init -q; git -C "$1" remote add origin "git@example.com:acme/$2.git"
       ( cd "$1" && bash "$IC" register --name "$2" --describe "fixture $2" "${@:3}" >/dev/null 2>&1 ); }
W="$TMP/hop-w"
mk "$W" hop-w; mk "$TMP/hop-hq" hop-hq; mk "$TMP/hop-two" hop-two; mk "$TMP/hop-hand" hop-hand

# The stub: argv, one argument a line, into $TMP/argv; then the answer of the mode.
E="$TMP/hop acc/bin/echelon"; mkdir -p "$TMP/hop acc/bin"
cat > "$E" <<STUB
#!/bin/bash
[ -n "\${STUB_MODE:-}" ] || printf '%s\n' "\$@" > "$TMP/argv"
F="$TMP/private hq/signals/sources.yaml, topics"
case "\${STUB_MODE:-\$(cat "$TMP/mode")}" in
  one)     echo "hop-hq — тема «кейтеринг»: \$F" ;;
  hand)    echo "hop-hand (рука hop-hq) — тема «кейтеринг»: \$F" ;;
  two)     echo "hop-hq — тема «кейтеринг»: \$F"; echo "hop-two — проект Jira FOO: \$F" ;;
  self)    echo "hop-w — тема «кейтеринг»: \$F" ;;
  strange) echo "hop-gone — тема «кейтеринг»: \$F" ;;
  old-ok)  echo hop-hq ;;
  old)     echo "echelon hq: error: unrecognized arguments: --topic" >&2; exit 2 ;;
  broken)  echo "hop-hq — тема «кейтеринг»: \$F"; echo "mcp.yaml: bad" >&2; exit 1 ;;
  none)    echo "подсказка, не ответ: hop-hq ждёт задачи" >&2; echo "не нашлось" >&2; exit 3 ;;
  empty)   ;;
  noise)   echo "hop-hq — тема «кейтеринг»: \$F"; echo "hop-two: файл не разобран" >&2 ;;
  hang)    echo "\$\$" > "$TMP/hang.pid"; echo "hop-hq — тема «кейтеринг»: \$F"; sleep 60 & echo \$! >> "$TMP/hang.pid"; wait ;;
esac
STUB
chmod +x "$E"
mode() { echo "$1" > "$TMP/mode"; rm -f "$TMP/argv"; }
r() { ( cd "$W" && bash "$IC" resolve "$@" 2>&1 ); }
s() { ( cd "$W" && bash "$IC" send "$@" 2>&1 ); }
letters() { find "$VDM_INTERCOM_ROOT" -name '*.md' | grep -c . ; }

printf '[no access layer — the text every other case is compared with]\n'
mode one
R0="$(r кейтеринг)"; eq "resolve refuses, exit 2" "$?" 2
S0="$(s кейтеринг menu)"; eq "send refuses, exit 2" "$?" 2
RS0="$(r hop-h)"; SS0="$(s hop-h menu)"
says "…with nothing similar" "$S0" "Nothing similar in the directory"
says "…or with the similar ones" "$SS0" "• hop-hq"
[ ! -f "$TMP/argv" ] && ok "nobody was asked" || bad "the stub ran with no access layer"

mk "$TMP/hop acc" hop-acc --role access-layer
eq "the access layer is found" "$(cd "$W" && bash "$IC" role access-layer --path)" "$TMP/hop acc"

# The call that hangs costs its whole limit, so it runs beside the rest; read at the end.
( t0=$SECONDS; cd "$W"; STUB_MODE=hang bash "$IC" resolve кейтеринг > "$TMP/hang.out" 2>&1
  echo "$((SECONDS - t0))" > "$TMP/hang.took" ) & HANG=$!

printf '[the answer is a candidate, the refusal stays]\n'
mode one
out="$(r кейтеринг)"; eq "resolve still exits 2" "$?" 2
says "RED: resolve names the keeper" "$out" "• hop-hq — тема «кейтеринг»"
says "…and still says the name is unknown" "$out" 'no agent is registered as "кейтеринг"'
says_not "no path to the HQ's file" "$out" "sources.yaml"
eq "nothing but the refusal on stdout" "$(cd "$W" && bash "$IC" resolve кейтеринг 2>/dev/null)" ""
out="$(s кейтеринг menu)"; eq "send still exits 2" "$?" 2
says "RED: send names the keeper" "$out" "• hop-hq — тема «кейтеринг»"
says "RED: …and the command with the identity alone" "$out" "intercom send hop-hq menu"
says "…the form that records a name is for an agent's name" "$out" "intercom send 'кейтеринг' menu --to <identity>"
says_not "no path in send either" "$out" "sources.yaml"
says_not "RED: the keeper is never offered as --to" "$out" "--to hop-hq"
eq "nothing is written" "$(letters)" 0
out="$(s hop-h menu)"; says "similar agents are still listed" "$out" "• hop-hand"
[ "$(s кейтеринг menu --first-contact >/dev/null; [ -f "$VDM_INTERCOM_ROOT/кейтеринг/menu.md" ] && echo y)" = y ] \
  && ok "--first-contact still sends" || bad "--first-contact no longer sends"
( cd "$W" && bash "$IC" send hop-hq menu >/dev/null 2>&1 )
eq "the printed form delivers and records no name" "$(jq -r '.names | join(",")' "$VDM_INTERCOM_ROOT/_registry/hop-hq.json")" "hop-hq"

printf '[a hand, two, this project, an agent the directory does not know]\n'
mode hand; out="$(s кейтеринг m2)"
says "RED: a hand is named with its HQ" "$out" "• hop-hand (hop-hq is its HQ) — тема «кейтеринг»"
says "…and the letter goes to the hand" "$out" "intercom send hop-hand m2"
mode two; out="$(s кейтеринг m2)"
says "RED: two — both named" "$out" "• hop-two — проект Jira FOO"
says "…no one is picked for the sender" "$out" "intercom send <one of them> m2"
says_not "…nor a command with the first" "$out" "intercom send hop-hq m2"
mode self; out="$(s кейтеринг m2)"
says "RED: the subject is this project's own" "$out" "• hop-w (this project) — тема «кейтеринг»"
says_not "…no letter to itself" "$out" "intercom send hop-w"
mode strange; eq "a keeper with no entry is no address — the former text" "$(r кейтеринг)" "$R0"

printf '[no answer — the former text, not a line of noise]\n'
for m in old old-ok broken none empty; do
  mode "$m"
  eq "resolve, $m" "$(r кейтеринг)" "$R0"
  eq "send, $m" "$(s кейтеринг menu2)" "${S0//menu/menu2}"
  [ -f "$TMP/argv" ] && ok "…and it was asked ($m)" || bad "the stub was not asked ($m)"
done
mode none; eq "with similar agents too" "$(r hop-h)" "$RS0"
eq "…send as well" "$(s hop-h menu)" "$SS0"
mode noise; says_not "its stderr stays out" "$(r кейтеринг)" "не разобран"
chmod -x "$E"; mode one; eq "echelon that cannot be run" "$(r кейтеринг)" "$R0"; chmod +x "$E"

printf '[the words go as one argument]\n'
mode one
for w in 'два слова' "it's \"q\" \$(x) \`y\`" '-x' '--obligations' '*'; do
  rm -f "$TMP/argv"; r "$w" >/dev/null
  eq "RED: resolve «${w}»" "$(cat "$TMP/argv" 2>/dev/null)" "hq"$'\n'"--topic=$w"
done
rm -f "$TMP/argv"; s 'два "слова"' m3 >/dev/null
eq "RED: send as well" "$(cat "$TMP/argv" 2>/dev/null)" 'hq'$'\n''--topic=два "слова"'
rm -f "$TMP/argv"; r hop-hq >/dev/null; [ ! -f "$TMP/argv" ] && ok "a known name asks nobody" || bad "a known name asked"

printf '[a call that hangs]\n'
wait "$HANG"; took="$(cat "$TMP/hang.took")"
eq "the former text" "$(cat "$TMP/hang.out")" "$R0"
[ "$took" -lt 40 ] && ok "it is cut (${took}s of 60)" || bad "it waited ${took}s"
left=0; while IFS= read -r p; do kill -0 "$p" 2>/dev/null && left=1; done < "$TMP/hang.pid"
eq "nothing of the call is left running" "$(wc -l < "$TMP/hang.pid" | tr -d ' ') $left" "2 0"

printf '\nintercom-subject: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
