#!/bin/bash
# intercom-registry.test.sh — the commands that write the agent directory write what
# they were asked to, and a registration never records a path that is not one.
#
# Field cases (crystal intercom-registry-write-guards):
#   - `describe <another agent>`, asked as a question ("where is its checkout?"),
#     became the asker's own description; `describe --help` stored the word `--help`;
#   - a registration outside git recorded the path "". A reader that resolves it gets
#     its own working directory, so one agent's inbox passed for another's, and a
#     session was woken by a letter that was not its own.
#
# "Nothing written" is the whole registry compared byte for byte, the stamps included.
#
# No commit anywhere. Run: bash tests/intercom-registry.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/intercom-common.sh, plugins/vdm/scripts/intercom.sh

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable, so the suite can be watched go red on a copy of the plugin.
PLUGIN="${VDM_PLUGIN:-$REPO_ROOT/plugins/vdm}"
IC="$PLUGIN/scripts/intercom.sh"
HOOK="$PLUGIN/scripts/intercom-identity-check.sh"
COMMON="$PLUGIN/scripts/intercom-common.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac
}

command -v jq >/dev/null 2>&1 || { printf 'intercom-registry tests need jq — skipping (0 assertions).\n'; exit 0; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t intercomregistry)
trap 'rm -rf "${TMP:?}"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export VDM_INTERCOM_ROOT="$TMP/store" HOME="$TMP/home" TMPDIR="$TMP/tmp"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
REG="$VDM_INTERCOM_ROOT/_registry"
mkdir -p "$HOME" "$TMPDIR" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"; chmod +x "$TMP/bin/vdx"
export PATH="$TMP/bin:$PATH"

mkrepo() { mkdir -p "$1"; git -C "$1" init -q .; git -C "$1" remote add origin "https://example.com/acme/$2.git"; }
snap() { local f; for f in "$REG"/*.json; do printf '%s\n' "$f"; cat "$f"; done; }
desc() { jq -r '.description' "$REG/$1.json"; }
paths() { jq -c '.paths' "$REG/$1.json"; }

mkrepo "$TMP/widget" widget
mkrepo "$TMP/gadget" gadget
( cd "$TMP/widget" && bash "$IC" register --name 'the widget' --describe 'The widget service' ) >/dev/null 2>&1
( cd "$TMP/gadget" && bash "$IC" register --name 'the gadget' --name 'shared' --describe 'The gadget service' ) >/dev/null 2>&1
eq "the canary: two agents, each with its own description" "$(desc widget) / $(desc gadget)" "The widget service / The gadget service"
mkdir -p "$TMP/keep"; cp "$REG"/*.json "$TMP/keep/"

# refused <what> <words the refusal carries> <args…> — run in widget: exit non-zero,
# the reason named, not a byte of the registry changed.
refused() {
  local what="$1" why="$2" before out rc; shift 2
  before="$(snap)"
  out="$( cd "$TMP/widget" && bash "$IC" "$@" 2>&1 )"; rc=$?
  says "RED: $what: refused, saying why" "$out" "$why"
  if [ "$rc" -ne 0 ]; then ok "…with a failing exit"; else bad "…with a failing exit" "rc=0"; fi
  if [ "$(snap)" = "$before" ]; then ok "…and nothing is written"; else bad "…and nothing is written" "$what"; cp "$TMP"/keep/*.json "$REG/"; fi
}

printf '\n[describe is not a question about another agent]\n'
refused "describe <identity>"          "is an agent, not a description" describe gadget
refused "describe <a human name>"      "is an agent, not a description" describe 'The Gadget'
refused "describe --for X <identity>"  "is an agent, not a description" describe --for widget gadget
refused "describe <own identity>"      "is an agent, not a description" describe widget
out="$( cd "$TMP/widget" && bash "$IC" describe gadget 2>&1 )"
says "RED: …the refusal answers what was asked: that agent's line" "$out" "The gadget service"
says "…where its checkout is listed" "$out" "intercom directory -v"
says "…and what tells an agent by a name" "$out" "intercom resolve 'gadget'"
cp "$TMP"/keep/*.json "$REG/"
# A name two entries claim (a registry edited by hand) is a name all the same.
jq '.names += ["shared"]' "$REG/widget.json" > "$TMP/w" && cp "$TMP/w" "$REG/widget.json"
refused "describe <a name two agents claim>" "is an agent, not a description" describe shared
cp "$TMP"/keep/*.json "$REG/"

printf '\n[a flag is not a text, a name or a role]\n'
refused "describe --unknown"           "unknown option --colour" describe --colour
refused "describe <text> --unknown"    "unknown option --colour" describe 'A service' --colour
refused "names add --unknown"          "unknown option --colour" names add --colour
refused "names add <name> --unknown"   "unknown option --colour" names add 'fine name' --colour
refused "names rm --unknown"           "unknown option --colour" names rm --colour
refused "roles add --unknown"          "unknown option --colour" roles add --colour
refused "roles rm --unknown"           "unknown option --colour" roles rm --colour
refused "unregister <identity> --unknown" "unknown option --colour" unregister gadget --force --colour
refused "register --describe <flag>"   "--describe needs a value" register --describe --same-project
refused "register --name <flag>"       "--name needs a value" register --name --same-project
refused "register --role <flag>"       "--role needs a value" register --role --same-project

printf '\n[--help is help]\n'
for c in "describe" "names" "names add" "names rm" "roles" "roles add" "roles rm" "register" "unregister" "describe --for gadget" "register --describe"; do
  for h in --help -h; do
    before="$(snap)"
    # shellcheck disable=SC2086
    out="$( cd "$TMP/widget" && bash "$IC" $c $h 2>&1 )"; rc=$?
    says "RED: $c $h prints that command's help" "$out" "  intercom ${c%% *} "
    says_not "…and no other command's" "$out" "intercom whoami"
    eq "…exit 0" "$rc" "0"
    if [ "$(snap)" = "$before" ]; then ok "…and nothing is written"; else bad "…and nothing is written" "$c $h"; cp "$TMP"/keep/*.json "$REG/"; fi
  done
done

printf '\n[words left over are refused, not dropped]\n'
refused "describe with an unquoted text" "in single quotes" describe The widget service
refused "unregister of two at once"      "one at a time" unregister gadget widget --force

printf '\n[control: what is documented still writes]\n'
w() { ( cd "$TMP/widget" && bash "$IC" "$@" 2>&1 ); }
out="$(w describe 'A new line about widgets')"; rc=$?
eq "describe '<text>' writes" "$rc $(desc widget)" "0 A new line about widgets"
says "…and says whose" "$out" "description of widget: A new line about widgets"
out="$(w describe --for gadget 'Gadgets, named from outside')"
eq "describe --for writes there" "$(desc gadget)" "Gadgets, named from outside"
says "…and says whose" "$out" "description of gadget: Gadgets"
w describe 'After the flag' --for=gadget >/dev/null
eq "…the flag after the text, with =" "$(desc gadget)" "After the flag"
w describe widgetry >/dev/null
eq "one word that is no agent is a description" "$(desc widget)" "widgetry"
w describe -- '--dashes first' >/dev/null
eq "after -- a text may begin with a dash" "$(desc widget)" "--dashes first"
w describe -- --help >/dev/null
eq "…and even --help is one there" "$(desc widget)" "--help"
w describe -- '--dashes first' >/dev/null
out="$(w describe)"
eq "describe alone shows, writes nothing" "$out" "description of widget: --dashes first"
out="$(w names add gizmo 'big gizmo')"
says "names add takes several" "$out" "names of widget: the widget, gizmo, big gizmo"
out="$(w names add --for gadget -- '--odd')"
says "names add -- takes a name with a dash, for whom it says" "$out" "names of gadget: the gadget, shared, --odd"
w names rm --for gadget -- --odd >/dev/null
eq "…and names rm -- frees one an old version stored" "$(jq -c .names "$REG/gadget.json")" '["the gadget","shared"]'
out="$(w roles add access-layer)"
says "roles add" "$out" "roles of widget: access-layer"
out="$(w roles rm --for widget access-layer)"
says "roles rm --for" "$out" "roles of widget: (none)"
w register --name third --describe 'Whole again' >/dev/null
eq "register --name --describe" "$(desc widget) $(jq -c .names "$REG/widget.json")" 'Whole again ["the widget","gizmo","big gizmo","third"]'
w register --describe=--dashed >/dev/null
eq "register --describe=<text> takes a dash: it cannot be the next flag" "$(desc widget)" "--dashed"

printf '\n[a registration records an absolute path or none]\n'
machine="$( . "$COMMON"; _intercom_machine_name )"
( cd "$HOME" && bash "$IC" check ) >/dev/null 2>&1
eq "the canary: check in the home directory registers the machine" "$(jq -r .identity "$REG/$machine.json" 2>/dev/null)" "$machine"
eq "RED: …with no path: home holds every project, it is no checkout" "$(paths "$machine")" "[]"
# The home directory may be named in the owner's own config; it is no checkout even so.
mkdir -p "$HOME/.claude"; printf '{"intercom":{"identity":"home-id"}}\n' > "$HOME/.claude/vdm-plugins.json"
( cd "$HOME" && bash "$IC" check ) >/dev/null 2>&1
eq "RED: …nor under an identity from its config" "$(paths home-id)" "[]"
rm -f "${HOME:?}/.claude/vdm-plugins.json"
mkdir -p "$TMP/vault"
( cd "$TMP/vault" && bash "$IC" register --name 'the vault' --describe 'Notes' ) >/dev/null 2>&1
eq "RED: a project outside git registers its own directory" "$(paths vault)" "[\"$TMP/vault\"]"
mkdir -p "$TMP/plain/.claude"; printf '{"intercom":{"identity":"plain-id"}}\n' > "$TMP/plain/.claude/vdm-plugins.json"
( cd "$TMP/plain" && bash "$IC" check ) >/dev/null 2>&1
eq "RED: …and so does one that is named in its config" "$(paths plain-id)" "[\"$TMP/plain\"]"
# A folder's config is the folder's word about itself. Opened, it must not write itself
# into the entry of an agent already there: `role --path` leads to a program that is run.
mkdir -p "$TMP/claims/.claude"; cp "$TMP/plain/.claude/vdm-plugins.json" "$TMP/claims/.claude/"
( cd "$TMP/claims" && bash "$IC" check; printf '{}' | bash "$HOOK" ) >/dev/null 2>&1
eq "RED: a folder that claims a registered identity adds no path by being opened" "$(paths plain-id)" "[\"$TMP/plain\"]"
( cd "$TMP/claims" && bash "$IC" register ) >/dev/null 2>&1
eq "…an explicit register does" "$(paths plain-id)" "[\"$TMP/plain\",\"$TMP/claims\"]"
# A repository says the same two ways: a committed config, or a remote that ends in the
# name of another agent's.
open_it() { ( cd "$1" && bash "$IC" check; printf '{}' | bash "$HOOK" ) >/dev/null 2>&1; }
mkrepo "$TMP/claims-git" other; mkdir -p "$TMP/claims-git/.claude"
printf '{"intercom":{"identity":"gadget"}}\n' > "$TMP/claims-git/.claude/vdm-plugins.json"
open_it "$TMP/claims-git"
eq "RED: a repository whose config claims a registered identity adds no path by being opened" "$(paths gadget)" "[\"$TMP/gadget\"]"
mkdir -p "$TMP/claims-bare/.claude"; git -C "$TMP/claims-bare" init -q .
cp "$TMP/claims-git/.claude/vdm-plugins.json" "$TMP/claims-bare/.claude/"
open_it "$TMP/claims-bare"
eq "RED: …nor one with no remote at all" "$(paths gadget)" "[\"$TMP/gadget\"]"
mkdir -p "$TMP/same-slug"; git -C "$TMP/same-slug" init -q .; git -C "$TMP/same-slug" remote add origin https://example.org/someone/gadget.git
open_it "$TMP/same-slug"
eq "RED: …nor another project whose remote ends in the same name" "$(paths gadget)" "[\"$TMP/gadget\"]"
# An entry without a remote has nothing to disagree with: opened once, a claimant would
# leave its own remote there, and opened again it would be known by it.
mkrepo "$TMP/claims-vault" vault
open_it "$TMP/claims-vault"; open_it "$TMP/claims-vault"
eq "RED: …nor into an entry that has no remote, the second time either" "$(jq -c '[.paths, .remote, .remotes]' "$REG/vault.json")" "[[\"$TMP/vault\"],null,[]]"
git -C "$TMP/vault" init -q .; git -C "$TMP/vault" remote add origin https://example.com/acme/vault.git
open_it "$TMP/vault"
eq "a project already there that got a remote records it" "$(jq -c '[.paths, .remote]' "$REG/vault.json")" "[[\"$TMP/vault\"],\"https://example.com/acme/vault.git\"]"
rm -rf "${TMP:?}/vault/.git"
mkrepo "$TMP/gadget-2" gadget
open_it "$TMP/gadget-2"
eq "a second clone of the same remote is added by being opened" "$(paths gadget)" "[\"$TMP/gadget\",\"$TMP/gadget-2\"]"
mkrepo "$TMP/gadget-3" gadget; mkdir -p "$TMP/gadget-3/.claude"; cp "$TMP/claims-git/.claude/vdm-plugins.json" "$TMP/gadget-3/.claude/"
open_it "$TMP/gadget-3"
eq "…with its identity in the config too" "$(jq -c '.paths[2]' "$REG/gadget.json")" "\"$TMP/gadget-3\""
( cd "$TMP/same-slug" && bash "$IC" register --same-project ) >/dev/null 2>&1
eq "…and a mirror, once confirmed" "$(jq -c '.paths[3]' "$REG/gadget.json")" "\"$TMP/same-slug\""
jq --arg p "$TMP/gadget" '.paths = [$p]' "$REG/gadget.json" > "$TMP/s" && cp "$TMP/s" "$REG/gadget.json"
# In .git the remote answers and the toplevel does not: the identity is right, and the
# directory is no checkout.
( cd "$TMP/gadget/.git" && bash "$IC" check ) >/dev/null 2>&1
eq "RED: inside .git nothing is added" "$(paths gadget)" "[\"$TMP/gadget\"]"

printf '\n[an entry spoiled earlier is repaired by the next registration]\n'
spoil() { jq --argjson p "$2" '.paths = $p | .updated = "2020-01-01T00:00:00Z"' "$REG/$1.json" > "$TMP/s" && cp "$TMP/s" "$REG/$1.json"; }
spoil widget "[\"\", \"$TMP/elsewhere\", \"rel/dir\", \".\", \"$TMP/widget\"]"
( cd "$TMP/widget" && printf '{}' | bash "$HOOK" ) >/dev/null 2>&1
eq "RED: a session start drops the empty and the relative, keeps the rest in order" "$(paths widget)" "[\"$TMP/elsewhere\",\"$TMP/widget\"]"
spoil widget "[\"\", \"$TMP/widget\"]"
( cd "$TMP/widget" && bash "$IC" register ) >/dev/null 2>&1
eq "RED: …register does" "$(paths widget)" "[\"$TMP/widget\"]"
spoil "$machine" '[""]'
( cd "$HOME" && bash "$IC" check ) >/dev/null 2>&1
eq "RED: …check in the home directory does" "$(paths "$machine")" "[]"
spoil "$machine" "[\"$TMP/marker\", \"\"]"
out="$( cd "$HOME" && printf '{}' | bash "$HOOK" 2>&1 )"
eq "RED: …a session start in the home directory does" "$(paths "$machine")" "[\"$TMP/marker\"]"
eq "…and says nothing there, as before" "$out" ""
if [ "$(jq -r .updated "$REG/$machine.json")" != "2020-01-01T00:00:00Z" ]; then ok "RED: …the change is stamped"; else bad "RED: …the change is stamped"; fi
spoil vault '[""]'
( cd "$TMP/vault" && printf '{}' | bash "$HOOK" ) >/dev/null 2>&1
eq "RED: …a session start in a project outside git does" "$(paths vault)" "[]"
( cd "$TMP/vault" && bash "$IC" register ) >/dev/null 2>&1
eq "…and register gives it its path back" "$(paths vault)" "[\"$TMP/vault\"]"
before="$(snap)"
( cd "$HOME" && printf '{}' | bash "$HOOK"; cd "$TMP/vault" && printf '{}' | bash "$HOOK" ) >/dev/null 2>&1
if [ "$(snap)" = "$before" ]; then ok "a clean entry is not rewritten"; else bad "a clean entry is not rewritten"; fi
rm -f "${REG:?}/${machine:?}.json"
( cd "$HOME" && printf '{}' | bash "$HOOK" ) >/dev/null 2>&1
if [ ! -e "$REG/$machine.json" ]; then ok "a session start in the home directory still registers nobody"; else bad "a session start in the home directory still registers nobody"; fi

printf '\n[a reader passes over a path that is not one]\n'
# Read from the project whose directory "" and "." would turn into.
( cd "$TMP/gadget" && bash "$IC" roles add access-layer ) >/dev/null 2>&1
spoil gadget "[\"\", \".\", \"sub\", \"$TMP/gadget\"]"
mkdir -p "$TMP/widget/sub"
eq "RED: role --path names the checkout, not the asker's directory" "$( cd "$TMP/widget" && bash "$IC" role access-layer --path 2>&1 )" "$TMP/gadget"
eq "RED: whose directory is this: the spoiled entry claims none" \
  "$( cd "$TMP/widget" && . "$COMMON" && _intercom_owners | grep "gadget$" )" "$TMP/gadget	gadget"
out="$( cd "$TMP/widget" && bash "$IC" directory -v 2>&1 | grep -A2 '• gadget' | grep 'paths:' )"
eq "RED: directory -v lists the real one" "$(printf '%s' "$out" | sed 's/^ *//')" "paths:   $TMP/gadget"
spoil gadget '["", "."]'
out="$( cd "$TMP/widget" && bash "$IC" role access-layer --path 2>&1 )"
says "RED: with none left, role --path says so" "$out" "none of its checkouts is on this machine"

# Whose call this is is asked of git once per command, not at each of a dozen uses
# (crystal intercom-suite-split, #1). Counted, not timed: the count is the same at any load.
echo "== the project's name is worked out once per call =="
mkdir -p "$TMP/count"
REAL_GIT="$(type -P git)"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/git.log"\nexec "%s" "$@"\n' "$TMP/count" "$REAL_GIT" > "$TMP/count/git"; chmod +x "$TMP/count/git"
printf 'Body.\n' > "$TMP/count/body.md"
: > "$TMP/count/git.log"
( cd "$TMP/widget" && PATH="$TMP/count:$PATH" bash "$IC" send gadget counted --body "$TMP/count/body.md" ) >/dev/null 2>&1
if [ -f "$VDM_INTERCOM_ROOT/gadget/counted.md" ]; then ok "the canary: the counted letter was sent"; else bad "the canary: the counted letter was sent"; fi
eq "RED: one send asks git for the remote once" "$(grep -c 'remote get-url' "$TMP/count/git.log")" "1"

# in_common <dir> <code> — the code run with the library, the place remembered in <dir>
in_common() { ( cd "$1" && bash -c '. "$1"; _intercom_remember_place; eval "$2"' _ "$COMMON" "$2" 2>&1 ); }
eq "the remembered name is the project's" "$(in_common "$TMP/widget" intercom_identity)" "widget"
eq "RED: a step into another checkout asks for that one" "$(in_common "$TMP/widget" "cd '$TMP/gadget'; intercom_identity; printf ' '; intercom_remote_url")" "gadget https://example.com/acme/gadget.git"
eq "RED: …and so does git pointed elsewhere" "$(in_common "$TMP/widget" "GIT_DIR='$TMP/gadget/.git' intercom_remote_url")" "https://example.com/acme/gadget.git"
eq "…back in its own it is itself" "$(in_common "$TMP/widget" "cd '$TMP/gadget'; cd '$TMP/widget'; intercom_identity")" "widget"
mkdir -p "$TMP/No Remote"; git -C "$TMP/No Remote" init -q .
eq "a repository with no remote: its directory, as ever" "$(in_common "$TMP/No Remote" 'printf "[%s][%s]" "$(intercom_identity)" "$(intercom_remote_url)"')" "[no remote][]"

# A name folded already is not sent through jq; whatever is not, still is.
for pair in 'widget=widget' 'a.b-2=a.b-2' 'a--b=a--b' '-x-=x' 'x-=x' 'The Widget=the-widget' 'a_b=a-b' 'WIDGET=widget' 'ACME/Widget=acme/widget' 'Ёж=Ёж'; do
  eq "RED: fold «${pair%%=*}»" "$(in_common "$TMP/widget" "_intercom_fold '${pair%%=*}'")" "${pair#*=}"
done

# A field of a letter's envelope is read by the shell, with no process of its own, and
# from the file as it is at that call: a letter taken meanwhile is seen taken.
echo "== a field of the envelope =="
L="$TMP/count/letter.md"
field() { ( . "$COMMON"; intercom_fm_field "$L" "$1" ) 2>&1; }
printf -- '---\nfrom: "hop a"\n  slug :\t x: y \nempty:\nq: """\nback: a\\nb $x `d`\nask: one\nask: two\n---\n\nbody: not a field\n' > "$L"
eq "quotes around the value go, its blanks stay" "$(field from)" "hop a"
eq "a value with a colon is whole, the blanks around it gone" "$(field slug)" "x: y"
eq "…one pair of quotes, no more" "$(field q)" '"'
eq "…and nothing in it is expanded" "$(field back)" 'a\nb $x `d`'
eq "the first of two" "$(field ask)" "one"
eq "a field with no value, and one that is not there" "[$(field empty)][$(field nope)]" "[][]"
eq "the text below the envelope is not one" "$(field body)" ""
printf '\357\273\277---\nfrom: b' > "$L"
eq "a byte order mark, and a last line with no end" "$(field from)" "b"
printf 'from: x\n---\nfrom: y\n' > "$L"
eq "a file with no envelope has no fields" "$(field from)" ""
printf -- '---\nslug: s\n---\n' > "$L"
eq "RED: a mark set between two reads is seen" "$(. "$COMMON"; _intercom_remember_place; a="$(intercom_fm_field "$L" taken)"; printf -- '---\nslug: s\ntaken: m/s\n---\n' > "$L.new"; mv -f "$L.new" "$L"; printf '[%s][%s]' "$a" "$(intercom_fm_field "$L" taken)")" "[][m/s]"
AWK_LOG="$TMP/count/awk.log"; : > "$AWK_LOG"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s"\nexec "%s" "$@"\n' "$AWK_LOG" "$(type -P awk)" > "$TMP/count/awk"; chmod +x "$TMP/count/awk"
out="$( cd "$TMP/gadget" && PATH="$TMP/count:$PATH" bash "$IC" check 2>&1 )"
says "the canary: the letter is listed" "$out" "counted"
eq "RED: check starts no process per field" "$(grep -c 'want=' "$AWK_LOG")" "0"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
