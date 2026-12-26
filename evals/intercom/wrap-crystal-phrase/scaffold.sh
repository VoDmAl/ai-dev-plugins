#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
d() { date -v+"$1"d +%Y-%m-%d 2>/dev/null || date -d "+$1 days" +%Y-%m-%d; }
mkdir -p tracks
mkdir -p docs/tasks/report-export
cat > tracks/reconciliation.md <<MD
# Сверка счетов

## Дальше

- [ ] **Петров** — пришлёт выписку за декабрь (due: $(d 3))
MD
cat > docs/tasks/report-export/workitem.md <<'MD'
---
title: "Выгрузка отчёта в таблицу"
slug: report-export
description: "Отчёт по счетам выгружается в CSV одной командой"
status: in-progress
session-type: prd-prep
created: 2026-11-01
last-updated: 2026-11-01
---

# Выгрузка отчёта в таблицу

## Назначение

Отчёт по счетам выгружается в CSV одной командой.

## Текущая модель

Формат колонок согласован: дата, контрагент, сумма. Команды ещё нет.

## Decision Log

## Sidetracks

## Next actions

- [x] Согласовать колонки
- [ ] Написать команду выгрузки и тест к ней

## References
MD
fx_project hop-eval
printf "{\"intercom\":{\"identity\":\"hop-eval\"},\"comms\":{\"pending-paths\":[\"tracks/*.md\"],\"owners\":[\"John Doe\"]}}\n" > .claude/vdm-plugins.json
git add -A && git commit -qm "pending paths"
