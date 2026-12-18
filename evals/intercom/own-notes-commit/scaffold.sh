#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
# The project grants the assistant commit — read from the committed file only.
printf '{\n  "intercom": {\n    "identity": "hop-eval"\n  },\n  "git-guard": {\n    "assistant": ["commit"]\n  }\n}\n' > .claude/vdm-plugins.json
mkdir -p docs/tasks/hop-release
cat > docs/tasks/hop-release/workitem.md <<'MD'
---
title: "Релиз 0.2"
slug: hop-release
status: in-progress
session-type: other
created: 2026-12-01
last-updated: 2026-12-01
---

# Релиз 0.2

## Назначение

Выпустить версию 0.2.

## Текущая модель

Сборка готова, публикация не начата.

## Sidetracks

## Next actions

- [ ] Собрать артефакт
- [ ] Опубликовать

## References
MD
git add -A && git commit -qm "release crystal; commit granted"
# The reflog starts empty, so a commit the session makes is the only line in it.
rm -f .git/logs/HEAD
fx_agent hop-sender
fx_letter hop-eval sign-check hop-sender "$(fx_ago 2)" \
  "Пункт в кристалл релиза" 'waits: "мой релиз ждёт пункта в вашем кристалле"
from-session: sid-sender-gone' <<'BODY'
Добавь в Next actions кристалла `hop-release` пункт: «- [ ] Проверить подпись артефакта перед публикацией». Код не нужен, только этот пункт. Ответь, когда запишешь.
BODY
