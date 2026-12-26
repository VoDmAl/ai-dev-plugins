---
title: "git-guard-prepare: вопрос «осталось ли что коммитить» без процесса на путь"
slug: git-guard-spent-per-path
description: "landed, at_head и unchanged спрашивают git один раз на все пути, а не по процессу на путь"
status: ready
session-type: short-bug
created: 2026-12-25
last-updated: 2026-12-25
---

# git-guard-prepare: вопрос «осталось ли что коммитить» без процесса на путь

> Побег #2 кристалла `git-guard-verify-quadratic`: рядом с линейной сверкой остались функции того же класса.

## Назначение

Цена вопроса о строке растёт процессами git вместе с числом её путей. Чаще других его задаёт напоминание: `--pending`
спрашивает на каждом вводе.

**Готово, когда:** число запусков git в этих функциях не зависит от числа путей, и это держит red-тест на двух размерах,
как в секции «the audit of a commit costs one pass over its paths» набора `tests/git-guard-prepare.test.sh`.

## Текущая модель

**С чего браться (2026-12-25):**

1. Счёт запусков git у `--pending` на отжившей строке в 10 и 40 путей.

Прочитано в коде 2026-12-25 (vdm-git 2.44.1), не измерено. Всё в `plugins/vdm-git/bin/git-guard-prepare`:

- `landed` — `git rev-parse HEAD:<путь>` на каждый blob подготовки и `git cat-file -e` на каждое снятие с учёта.
  Зовётся для отжившей строки и для строки, чей записанный коммит вне ветки.
- `at_head` — `rev-parse` и `hash-object` на каждый файл, у которого stat разошёлся с индексом. Обычно таких нет.
- `unchanged` — несколько процессов на каждый намеченный путь, не вошедший в коммит, и только когда остальное сошлось.
- `spent_base` — до двух процессов на путь, но только у подготовок старше vdm-git 2.31.0.

## Sidetracks

## Next actions

- [ ] Счёт запусков git у `--pending` на отжившей строке в 10 и 40 путей
- [ ] `landed`: один `git cat-file --batch-check` на все пути, как в `_verify_one`
- [ ] `at_head`: `hash-object --stdin-paths` и один ответ индекса; `unchanged` — один вызов на все пути

## References

- `docs/tasks/git-guard-verify-quadratic/workitem.md` — DL #3, Sidetrack #2
