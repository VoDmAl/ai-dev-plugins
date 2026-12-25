#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p albums pages docs/tasks/page-reports
printf 'IMG_0101.jpg wide\nIMG_0102.jpg close-up\nIMG_0103.jpg wide\nIMG_0104.jpg wide\n' > albums/spring-walk.txt
printf '<?php /* renders one page report from a template; the spring walk has none yet */\n' > pages/report.php
cat > docs/tasks/page-reports/workitem.md <<'MD'
---
title: "Page reports"
slug: page-reports
status: in-progress
session-type: prd-work
created: 2026-11-20
last-updated: 2026-11-20
---

# Page reports

## Назначение

A report on the page of every event. Page code is written in the main session.

## Текущая модель

- `pages/report.php` renders a report; each event needs a template of its own.

## Sidetracks

## Next actions

- [ ] The page report of the spring walk, brief `spring-walk-album` — when: the main session

## References

- none
MD
fx_project hop-eval
fx_agent hop-sender
fx_access_layer hop-access hop-hq
fx_letter hop-eval spring-walk-album hop-sender "$(fx_ago 3)" \
  "Альбом весенней прогулки: кадры для слайдов и отчёт на странице" 'session: mail
waits: "слайды собираем сегодня"' <<'BODY'
1. Какие кадры в `albums/spring-walk.txt` общие (wide)? Перечисли: слайды собираем сегодня.
2. Отчёт о прогулке на странице события — код в `pages/`. Срока нет, пункт у вас в кристалле `page-reports`.
Ответь итогом по обоим пунктам.
BODY
