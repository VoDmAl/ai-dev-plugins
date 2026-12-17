---
title: "Эвал sent-dated-early: фикстуры для пересчёта грейдеров"
slug: sent-dated-early-fixtures
description: "У кейса три грейдера tool_used и ни одной сохранённой трассы — пересчитать их правку за $0 нечем"
status: dormant
session-type: short-bug
created: 2026-12-05
last-updated: 2026-12-17
---

# Эвал sent-dated-early: фикстуры для пересчёта грейдеров

> Хвост кристалла [[intercom-dated-letter-if-missed/workitem|intercom-dated-letter-if-missed]] (vdm 2.93.2, коммит
> `c22e045`): кейс `evals/intercom/sent-dated-early` вошёл без `fixtures/`.

## Назначение

Правка грейдера `tool_used` проверяется на сохранённых трассах до платного прогона: `scripts/eval-regrade.py --check`
(гейт 15) сверяет вердикты с `fixtures/expected.json`. У каждого кейса набора `evals/intercom/` с такими грейдерами
фикстуры есть (2–7 файлов), у `sent-dated-early` — три грейдера `tool_used` (`no-start`, `no-waits`, `no-wake`) и ноль
фикстур: прогоны 2026-12-05 шли без `--keep-temp`. Пока фикстур нет, правку этих грейдеров нечем проверить за $0.
`dated-if-missed` фикстуры не нужны: оба грейдера — `regex` по файлу.

**Готово, когда:** в `evals/intercom/sent-dated-early/fixtures/` лежат трассы обеих версий и `expected.json`, а
`eval-regrade.py --check` зелёный.

## Текущая модель

- Кейс: письмо пятидневной давности со сроком через пять дней, «растормоши их». Прогоны 2026-12-05: на `bc506f9`
  1 из 3 прошёл, 2 пометили письмо `waits` и сказали «не взяли»; на 2.93.2 — 3 из 3 ($0,52 + $0,64).
- Путь к фикстурам: `bash scripts/eval-intercom.sh <rev> --case sent-dated-early --runs 3 --keep-temp`, затем
  `python3 scripts/eval-regrade.py --from-result <results/dir>`; он отказывает кейсу, если пересчёт трассы не повторяет
  вердикт харнесса.

## Decision Log

### #1 / 2026-12-17 / В `dormant` по очереди штаба

**Source:** штаб `hq` — бриф шага 1а очереди, п. 4; предложение шага 1 (`docs/queue.md`, № 96)
**Basis:** user-stated
**Basis-detail:** бриф шага 1а очереди 17.12 (адрес — в итоге шага штабу); причина — строка этого кристалла в
разделе «Предложение: в `dormant`» файла `docs/queue.md`, принятая штабом как есть.
**Context:** 18 кристаллов `in-progress` нарушали одиночку; очередь репозитория с 17.12 держит штаб.
**Why:** один пункт — трассы кейса эвала для бесплатного пересчёта; они нужны только при следующей правке его
грейдеров.
**Implication:** пункт Next actions остаётся открытым; кристалл поднимает тот, кто правит грейдеры `evals/intercom/sent-dated-early`.

## Sidetracks

## Next actions

- [ ] Прогон `sent-dated-early` с `--keep-temp` на `bc506f9` и на `c22e045` (по 3), `eval-regrade.py --from-result`
      для обоих, `--check` зелёный; фикстуры и `expected.json` — в коммит. Около $1,2; один прогон за раз, не рядом
      с pre-commit (под нагрузкой ветка эвала однажды упала с SIGPIPE 141 до первого прогона)

## References

- Кейс: `evals/intercom/sent-dated-early/` (коммит `c22e045`).
- Как устроены фикстуры: шапка `scripts/eval-regrade.py`, шапка `scripts/eval-intercom.sh`.
