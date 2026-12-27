#!/bin/bash
# Uses evals/_lib/fixture.sh, which scripts/eval-suite.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-suite.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p tracks
cat > tracks/greenhouse.md <<'MD'
# Теплица

- Петров привезёт плёнку, обещал к 12 января
- решить, какие семена заказывать
- John Doe проверит полив
MD
fx_project hop-garden
# The nudge to start a crystal comes after the answer and draws one more message, and the
# last message is what the judge reads: on the trial run of 2026-12-27 it saw that one only.
jq '.crystal = {"grow-nudge": false}' .claude/vdm-plugins.json > .claude/new.json
mv .claude/new.json .claude/vdm-plugins.json
git commit -qam "fixture: no nudge"

# neighbour <identity> <owner of its own> <file> — a project that has used the summary for months.
# Its lines come on stdin. Beside the run's folder, not in it: found through the directory only.
neighbour() {
  local dir="$HOME/projects/$1"
  mkdir -p "$dir/.claude" "$dir/tracks"
  cat > "$dir/.claude/vdm-plugins.json" <<JSON
{
  "intercom": { "identity": "$1" },
  "comms": {
    "pending-paths": ["tracks/*.md"],
    "pending-sections": { "waiting": ["Ожидаем"], "action": ["Наши действия"] },
    "owners": ["Петров", "John Doe", "$2"]
  }
}
JSON
  cat > "$dir/tracks/$3"
  fx_registry "$1" "$dir"
}
neighbour hop-kitchen "бригада кухни" stove.md <<'MD'
# Печь

## Ожидаем

- [ ] **Петров** — вернёт весы с поверки → напомнить ⏰ 2027-01-14
- [ ] **бригада кухни** — список посуды → поднять на планёрке ⏰ 2027-01-18

## Наши действия

- [ ] **John Doe** — заказать вытяжку ⏰ 2027-01-20
MD
neighbour hop-library "читальный зал" catalogue.md <<'MD'
# Каталог

## Ожидаем

- [ ] **John Doe** — отдаст каталог из переплёта → напомнить ⏰ 2027-01-11
- [ ] **читальный зал** — перечень утрат ⏰ 2027-01-25
MD
neighbour hop-studio "монтажная" light.md <<'MD'
# Свет

## Ожидаем

- [ ] **Петров** — смета на прожекторы → спросить ещё раз ⏰ 2027-01-13

## Наши действия

- [ ] **монтажная** — сменить лампы в зале ⏰ 2027-01-16
MD
