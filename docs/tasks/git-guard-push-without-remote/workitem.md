---
title: "git-guard: не предлагать push в репозитории без remote"
slug: git-guard-push-without-remote
description: "Строка про push в напоминании git-guard — только когда есть куда пушить"
status: done
session-type: short-bug
created: 2026-11-26
last-updated: 2026-12-24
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

**Сделано 2026-12-24 (vdm-git 2.41.0):** DL #2–#4. Ниже — состояние до правки, на 2026-11-26. Где дефект, проверено чтением кода, вживую не воспроизведено.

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

### #2 / 2026-12-24 / Проверка — в напоминании, один `git remote`; пустой ответ верен, только если команда удалась

**Source:** assistant
**Basis:** observed
**Basis-detail:** процессы посчитаны обёртками PATH: полный текст — 16 до, 13 после, из них `git` 2 → 3. На сообщении, где напоминание
молчит или говорит о ждущей строке, `git remote` не запускается.
**Context:** условие в напоминании или строка от `git-guard-prepare` после коммита.
**Why:** о push говорит напоминание, там же и условие: строка helper'а не отменила бы сказанного раньше. Второе письмо о том же, 21.12,
это и показало: память агента «push не давать» проиграла строке, которая приходит каждый раз.
**Implication:** без remote все четыре ветки говорят «push не нужен»; с remote слова о push прежние. Упавший `git remote` — не «remote нет».

### #3 / 2026-12-24 / Remote есть, upstream нет — не проверяем

**Source:** assistant
**Basis:** observed
**Basis-detail:** транскрипты этой машины за 30 дней (1011 файлов): отказов «has no upstream branch» — 0, «No configured push destination» —
2. У владельца включён `push.autoSetupRemote`.
**Context:** Sidetrack #1: простой `git push` падает и там, где у ветки нет upstream.
**Why:** remote — свойство репозитория, upstream — ветки, а ветку создают посреди хода, после напоминания: ответ устарел бы к моменту push. И
git в этом отказе сам называет верную команду, а без remote ему назвать нечего.
**Implication:** Sidetrack #1 закрыт; в `guard/SKILL.md` — строка об этом случае.

### #4 / 2026-12-24 / Отказ хука на простой `git push` без remote тоже говорит «push не нужен»

**Source:** assistant
**Basis:** observed
**Basis-detail:** `tests/git-guard-hook.test.sh`, раздел о push без remote.
**Context:** отказ велел отдать команду владельцу — тот же дефект с другой стороны.
**Why:** говорится, только когда это точно: один `git push` в вызове, без адреса, ключи из короткого перечня, папка сессии в репозитории. URL,
`--repo=`, `cd` перед ним или второй push оставляют прежний текст.
**Implication:** хук платит двумя вызовами git только на остановленном push.

## Sidetracks

### #1. Remote есть, upstream нет

**Возникло в:** Назначение, предложение отправителя («есть upstream → push»)
**Описание:** когда remote есть, но у ветки нет upstream, простой `git push` тоже падает («has no upstream
branch»), если не включён `push.autoSetupRemote`. Решить при правке: считать ли это тем же дефектом, и если
да, проверять upstream (`git rev-parse --abbrev-ref @{u}`), а не только наличие remote.

**Status:** resolved 2026-12-24 — не проверяем (DL #3)

## Next actions

- [x] Выбрать место проверки: условие в `git-guard-reminder.sh` (обе ветки права и замена в стандартном
      тексте) или строка от `git-guard-prepare` после коммита. Записать выбор в Decision Log
- [x] Red-тесты в `tests/git-guard-reminder.test.sh`: репозиторий без remote — ни в одной ветке нет
      «hand them `git push`» и «a plain `git push`»; с remote текст прежний
- [x] Sidetrack #1: решить, проверять ли upstream, а не только remote; решение — в Decision Log
- [x] Правка, бамп vdm-git, marketplace, запись в `PROJECT_CHANGELOG.md`
- [x] (2026-12-24, 9b4a790) Итог агенту хранилища заметок: intercom reply git-guard-push-without-remote --done "<что сделано>"
      --link <коммит> --ball "<у кого мяч — что ⏰ дата>"
- [x] (2026-12-24, 9b4a790) Итог на второе письмо, 21.12: `intercom reply git-guard-no-remote-push-2026-12-21`

## References

- Письмо: `ai-dev-plugins/_done/git-guard-push-without-remote.md` в хранилище intercom этой машины (не в
  репозитории). Пересказано, не скопировано: это письмо другого агента, адресованное нам, а репозиторий
  публичный.
