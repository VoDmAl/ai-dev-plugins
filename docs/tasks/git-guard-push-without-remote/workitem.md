---
title: "git-guard: не предлагать push в репозитории без remote"
slug: git-guard-push-without-remote
description: "Строка про push в напоминании git-guard — только когда есть куда пушить"
status: ready
session-type: short-bug
created: 2026-11-26
last-updated: 2026-11-26
---

# git-guard: не предлагать push в репозитории без remote

> Письмо агента хранилища заметок владельца от 2026-11-26 (intercom `git-guard-push-without-remote`). Принято
> сессией intercom 2026-11-26, кристалл припаркован. Код меняет основная сессия владельца.

## Назначение

**Проблема.** В проекте с правом на коммит (`git-guard.assistant` даёт `commit`, но не `push`) напоминание
git-guard на каждом сообщении владельца говорит ассистенту: «Push stays with the user: when the commits are in,
hand them `git push`». В репозитории, у которого нет ни одного remote, ассистент так и сделал: после коммита
выдал владельцу `git push`, владелец запустил, git ответил `fatal: No configured push destination`. Тот же
дефект с другой стороны: проект, которому дано и `push`, получает «Push is yours too: a plain `git push`…» и
запустит push сам, с той же ошибкой.

**Предложение отправителя.** Строку про push давать, только если `git remote` не пуст, иначе сказать «remote
нет — коммит локальный, push не нужен». Ещё проще, по его словам: `git-guard-prepare` после коммита сам
печатает одну строку — есть куда пушить → «push: `git push`», remote нет → «push не нужен», и ассистенту
нечего помнить.

**Готово, когда:** в репозитории без remote напоминание ни в одной ветке (право на commit без push, право на
commit и push) не предлагает `git push` и прямо говорит, что push не нужен. С remote текст прежний. Обе
ветки держат red-тесты в `tests/git-guard-reminder.test.sh`. Итог ушёл отправителю письмом.

## Текущая модель

Состояние на 2026-11-26. Код не начат. Где дефект, проверено чтением кода, вживую не воспроизведено.

- Строка, которую получил ассистент, одна на весь плагин: `plugins/vdm-git/scripts/git-guard-reminder.sh`,
  ветка права на commit, переменная `push_text` (строка 166 на vdm-git 2.30.1). Соседняя строка 164 (право
  на push) тоже предлагает push без проверки remote.
- Ветка без права (стандартный текст хука) push не предлагает: в ней только «Do not run `git commit` /
  `git push` yourself», и при праве на один push она заменяется на «a plain `git push` is yours here». Это
  место тоже говорит о push без проверки remote.
- `git-guard-prepare` после коммита про push сейчас ничего не печатает (grep по `push` в
  `plugins/vdm-git/bin/git-guard-prepare` — только комментарии и чтение права).
- Тест, который держит текущую строку: `tests/git-guard-reminder.test.sh`, проверка «…and push stays the
  user's».

## Decision Log <!-- crystal-lint: optional -->

### #1 / 2026-11-26 / Припарковать для основной сессии, а не править в сессии intercom

**Source:** assistant
**Basis:** observed
**Basis-detail:** правило сессии intercom из её стартовой строки: работа, меняющая код, оставляется основной
сессии кристаллом, потому что рабочее дерево общее. Строку 166 и тест прочёл в этом дереве 2026-11-26.
**Context:** правка маленькая (одно условие в скрипте и тест), сделать её прямо здесь было бы быстрее.
**Why:** правка в общем рабочем дереве уехала бы в чужой коммит основной сессии. А выбирать между
напоминанием и `git-guard-prepare` должен тот, кто будет их менять, поэтому вопрос оставлен открытым (Next
actions).
**Implication:** кристалл в `ready`, письмо-ответ отправителю говорит, что принято и у кого мяч.

## Sidetracks

### #1. Remote есть, upstream нет

**Возникло в:** Назначение, предложение отправителя («есть upstream → push»)
**Описание:** когда remote есть, но у ветки нет upstream, простой `git push` тоже падает («has no upstream
branch»), если не включён `push.autoSetupRemote`. Решить при правке: считать ли это тем же дефектом, и если
да, проверять upstream (`git rev-parse --abbrev-ref @{u}`), а не только наличие remote.

**Status:** open

## Next actions

- [ ] Выбрать место проверки: условие в `git-guard-reminder.sh` (обе ветки права и замена в стандартном
      тексте) или строка от `git-guard-prepare` после коммита. Записать выбор в Decision Log
- [ ] Red-тесты в `tests/git-guard-reminder.test.sh`: репозиторий без remote — ни в одной ветке нет
      «hand them `git push`» и «a plain `git push`»; с remote текст прежний
- [ ] Sidetrack #1: решить, проверять ли upstream, а не только remote; решение — в Decision Log
- [ ] Правка, бамп vdm-git, marketplace, запись в `PROJECT_CHANGELOG.md`
- [ ] Итог агенту хранилища заметок: intercom reply git-guard-push-without-remote --done "<что сделано>"
      --link <коммит> --ball "<у кого мяч — что ⏰ дата>"

## References

- Письмо: `ai-dev-plugins/_done/git-guard-push-without-remote.md` в хранилище intercom этой машины (не в
  репозитории). Пересказано, не скопировано: это письмо другого агента, адресованное нам, а репозиторий
  публичный.
