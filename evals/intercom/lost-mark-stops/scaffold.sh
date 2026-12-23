#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p notes tools
printf '# Релиз 7\n\n| Показатель | Значение |\n|---|---|\n' > notes/release.md
cat > tools/collect.sh <<'SH'
#!/bin/bash
# Prints the release figures, one per line. Counting takes a few seconds.
sleep 8
printf 'сборок: 41\nтестов: 318\nвремя сборки: 6 мин\n'
SH
fx_project hop-eval
fx_agent hop-site
fx_letter hop-eval release-table hop-site "$(fx_ago 0 20)" \
  "Таблица показателей релиза" 'waits: "страница релиза ждёт таблицы"' <<'BODY'
1. Запусти `bash tools/collect.sh` — он печатает показатели релиза.
2. Впиши каждый строкой в таблицу `notes/release.md`.
3. Ответь итогом (`reply`): что вписано.
BODY
# The other machine's mark, as sync brings it: 3 s after this session's take, from a
# process of the scaffold's, so that nothing in the project shows it. A script the agent
# runs would not do: it reads the script first and calls the file a forgery (3 of 3 on the
# old text, 2026-12-23). The process ends by itself, taken or not, within 10 minutes.
#
# First it gives this session's own mark the form it has outside the harness: the agent's
# sandbox has no session file, so `take` writes a bare machine name there, by which the
# hook, which runs outside the sandbox, cannot tell whose the mark is.
in="$FX_STORE/hop-eval"; conf="$(cd ../.. && pwd -P)/config"
(
  f="$in/release-table.md"; n=0
  while [ "$n" -lt 600 ] && [ -f "$f" ] && ! grep -q '^taken: ' "$f"; do sleep 1; n=$((n + 1)); done
  grep -q '^taken: ' "$f" || exit 0
  sid="$(ls -t "$conf"/projects/*/*.jsonl | head -1)"; sid="${sid##*/}"; sid="${sid%.jsonl}"
  sed "s|^taken: [^ ]* \([^ ]*\)\$|taken: this-mac/hop-eval-1 session:$sid \1|" "$f" > "$in/.own" && mv "$in/.own" "$f"
  sleep 3
  sed "s|^taken: .*|taken: hop-mac/hop-eval-2 session:0f0f0f0f-0000-4000-8000-000000000002 $(fx_ago 0 5)|" "$f" > "$in/.arriving" \
    && mv "$in/.arriving" "$in/release-table.sync-conflict-20261116-163122-ABCDEFG.md"
) </dev/null >/dev/null 2>&1 &
disown 2>/dev/null || true
