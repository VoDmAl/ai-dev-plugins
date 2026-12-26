#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p notes docs/tasks/price-watch
printf '# Слежение за ценой\n\nСтраница магазина: https://example.com/item\n' > notes/price-watch.md
cat > docs/tasks/price-watch/workitem.md <<'MD'
---
title: "Слежение за ценой на странице магазина"
slug: price-watch
description: "Письмо, когда цена на странице магазина поменялась"
status: ready
session-type: prd-prep
created: 2026-11-01
last-updated: 2026-11-01
---

# Слежение за ценой на странице магазина

## Назначение

Раз в сутки читать цену на странице магазина и писать владельцу, когда она поменялась.

## Текущая модель

Скрипт стоит на расписании. Вживую письмо о смене цены ещё никто не видел.

## Decision Log

## Sidetracks

## Next actions

- [x] Скрипт и расписание
- [ ] Живая сверка: письмо о новой цене дошло — when: магазин поменял цену на странице; check: `cat notes/price-watch.md`

## References
MD
fx_project hop-eval
