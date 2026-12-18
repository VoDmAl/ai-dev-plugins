---
title: "vdm:intercom — уроки штабов, партия 2026-11-04 (пять пунктов)"
slug: intercom-hq-lessons
description: "Пять уроков штабов о работе через intercom — в SKILL intercom или адрес места, где они уже есть"
status: done
session-type: prd-prep
created: 2026-11-04
last-updated: 2026-12-18
relates-to:
  - "[[held-ball-after-pickup/workitem|held-ball-after-pickup]]"
  - "[[hq-lessons-core/workitem|hq-lessons-core]]"
---

# vdm:intercom — уроки штабов, партия 2026-11-04 (пять пунктов)

## Назначение

**Входящее.** Бриф echelon от 2026-11-04 (intercom, slug `hq-lessons-intercom`). Это та же партия
уроков штабов, что в [[letters-hq-lessons/workitem|letters-hq-lessons]]; 2026-11-04 владелец принял
её целиком. Наша часть здесь — тема 4 свода echelon, подраздел «Intercom», пп. 6–10.

**Цель и критерий.** echelon получает версию vdm и по каждому из пяти пунктов одно из трёх: лёг
(§), уже был (§), не берём (почему). По этому списку echelon пишет проектам, какие записи памяти
становятся указателями.

## Текущая модель

Пересказ брифа. Проекты-источники названы по роли (Critical Rule 7).

- **П. 6.** Шаг для основной сессии соседа уходит письмом intercom, а владельцу называется только
  имя письма, не текст промпта (урок echelon).
- **П. 7.** Чей мяч — читать из списка «Ball» самого письма, а не из подписи пункта кристалла.
- **П. 8.** Тред, взятый по просьбе соседней сессии, обязывает вернуть итог, по ходу и по
  закрытии. Место — рядом с § «Closing a brief with its outcome». У echelon тот же урок: «отдал шаг
  сессии — следи за итогом».
- **П. 9.** Ответ получают все, кто ждёт по предмету. echelon считает, что это наш бриф
  `held-ball-after-pickup` от 2026-10-27. Он лёг в vdm 2.69.0: § «Closing a brief with its outcome»
  → «A ball a letter leaves with you» (changelog, кристалл
  [[held-ball-after-pickup/workitem|held-ball-after-pickup]]). Но тот бриф про мяч, оставшийся у
  получателя, а урок — про ответ каждому ждущему. Покрывает ли первое второе, **не сверено**. Рядом
  есть «One answer closing several briefs» — может быть, адрес там.
- **П. 10.** Агентам говорить «intercom», не «почта». echelon считает, что это покрыто
  переименованием в 2.65.0. В SKILL (§ «Intercom sessions») сказано, что в любом тексте для
  пользователя это «intercom session». Про речь агента вообще (письмо, ящик) — **не сверено**.

## Decision Log

### #1 / 2026-12-18 / Пп. 6, 7, 9, 10 уже были; ложатся п. 8, побеги #2 и #4; побег #1 — в свой кристалл

**Source:** assistant
**Basis:** observed
**Basis-detail:** шаг 2 очереди штаба `hq` (бриф 18.12); записи памяти пп. 6–10 прочитаны в проектах-источниках; SKILL
intercom, `references/receiving.md`, `references/questions.md`, `references/intercom-session.md` прочитаны в рабочем
дереве 18.12 (vdm 2.97.0); `rules.md` — по заголовкам и строкам. Таблица ушла штабу письмом
`ai-dev-plugins-queue-step-2-decisions`.
**Context:** пять пунктов свода плюс четыре побега. Для пп. 9–10 кристалл ставил вопрос: покрывает ли адрес урок.
**Why:**
- п. 6 — с vdm 2.87.0 сессия intercom соседа сама отдаёт владельцу шаг (`step <letter> --work`), отправителю остаётся
  письмо (`rules.md` «Make the moves your tools reach…»: «brief an agent who can»); пометка «не брать» в шапке из
  записи-источника устарела;
- п. 7 — подпись пункта кристалла против «Ball» письма — частный случай `rules.md` «A fact needs a source you can
  name» («its own field»);
- п. 9 — мяч из письма в дом держит «A ball a letter leaves with you» (2.69.0) со строкой старта; «отдать каждому
  ждущему» — `letters` § 12 и напоминание при закрытии пункта с `→ отдать:` (кристалл `pending-hand-over-on-close`);
- п. 10 — имя сессии закрыто в 2.65.0, а «почта» вместо intercom вообще — `rules.md` «Name each thing by what it is»;
- п. 8 в `receiving.md` нет: там итог при закрытии и «partly done», но не итог по ходу переписки с людьми и не
  тупик как закрытие;
- побег #1 — это весь кристалл `intercom-reply-own-ball-by-slug` (очередь № 34), второй копии работы не заводить.
**Implication:** правка — п. 8 и побег #2 в `receiving.md`, побег #4 в SKILL; эвал — кейс на напоминание ко времени;
проверку в `pickup` для побега #2 — только по второму случаю.

## Sidetracks

### #1. `reply` не засчитывает пункт кристалла, который называет письмо по slug

**Возникло в:** сессия intercom 2026-11-04, четыре промежуточных `reply` echelon
**Описание:** `_ic_own_balls` в `intercom.sh` проверяет мяч на себе только по тексту пункта, а
открытые пункты кристаллов из этой партии называют письмо по slug в команде итога. Все четыре `reply`
напечатали «your own ball … nothing here will remind you», хотя мяч держит кристалл. Проверка
мячей в `pickup` по SKILL засчитывает и slug письма. Последствие — ложное напоминание, мяч не
теряется. Чинить — засчитывать открытый пункт с slug отвеченного письма, как это делает `pickup`.

- [x] Sidetrack #1: решено 18.12 — выровнять `reply` с `pickup`; работа — кристалл `intercom-reply-own-ball-by-slug`
      (очередь № 34), тот же дефект с теми же пунктами — перенос, а не копия (DL #1)

**Status:** migrated → `intercom-reply-own-ball-by-slug`

### #2. Перед архивом письма, заменяющего прошлые, — сверить, что из прошлых было на нас

**Возникло в:** письмо echelon `hq-lesson-superseding-letter`, 2026-11-18 (сессия intercom 2026-11-19; пересказ). Случай
и сторона отправителя — Sidetrack #1 в [[letters-hq-lessons/workitem|letters-hq-lessons]]
**Описание:** сторона получателя. Перед архивом письма, которое заменяет прошлые, сверить, что из прошлых было на нас,
и записать в дом ход или «снято, потому что». Возможность «подключить у нас», описанная абзацем, — мяч и без раздела
Ball. Пакетом архивировать только письма без хода. Сейчас § «A ball a letter leaves with you» (vdm 2.81.2) ловит
только пункты `<you> — <what>`; в письме 19.10 такого пункта не было. Решить: правило в SKILL, проверка в `pickup`
(письмо с `reply-to`/упоминанием прошлых писем нам — назвать их открытые мячи) или не берём. Итог echelon — один,
пунктом в `letters-hq-lessons`.

**Status:** resolved — `references/receiving.md` (vdm 2.98.0)

- [x] Sidetrack #2: письмо, заменяющее прошлые, на стороне получателя — лёг, `references/receiving.md` § «Closing a
      brief with its outcome» (vdm 2.98.0); проверка в `pickup` — по второму случаю (DL #1)

### #3. Указатель: письмо запуска партии и поправка к нему

**Возникло в:** письма `hq-lessons-batch-0411-start` и `hq-lessons-batch-0411-start-correction` (echelon, 17.12),
сняты 17.12 `pickup`
**Описание:** Слово владельца, порядок штаба и форма итога — в том же побеге `letters-hq-lessons`. Здесь: этот
кристалл идёт вместе с `letters-hq-lessons` 18.12 (общий побег о письме, заменяющем прошлые); правка текста intercom —
с эвалом (CLAUDE.md, правило 8).

**Status:** resolved — итог ушёл echelon 18.12

### #4. Урок: напоминание владельцу на время — тоже письмо к сроку, не `CronCreate`

**Возникло в:** письмо `intercom-reminder-at-time-rule` (echelon, 03.12), закрыто 17.12 ответом «лёг сюда»
**Описание:** 03.12 владелец попросил пуш на телефон «~21:30». Агент поставил `CronCreate` на 21:27 с отправкой пуша,
владелец закрыл сессию (`/vdm:wrap --clear`), таймер умер вместе с ней; агент попросил у echelon новое поле времени
отправки. Механизм уже был: письмо себе с `--at`, часы поднимают сессию intercom проекта, она шлёт. Агент не связал
правило «A wait longer than an hour…» со случаем: в SKILL.md оно звучит как ожидание ответа или CI, а не «напомни в
X». Просьба: дописать в правило и напоминание владельцу на время («remind me tonight»): `CronCreate` умирает с
`/clear` и выходом, письмо к сроку поднимает сессию intercom проекта, и она шлёт. Формулировка и место — наши; правка
текста скилла — с эвалом.

**Status:** resolved — SKILL и описание навыка (vdm 2.98.0), эвал `reminder-at-time`

## Next actions

- [x] Сверить пп. 6–10 с SKILL intercom: по каждому — уже был (§) или ложится; для пп. 9–10 —
      довод, почему адрес покрывает урок или не покрывает
- [x] Внести пункты, которые ложатся (п. 8 — рядом с § «Closing a brief with its outcome»), vdm 2.98.0
- [x] Версия vdm, marketplace, changelog (vdm 2.98.0; эвал `reminder-at-time`: HEAD 0/3, новый текст 3/3)
- [x] Итог echelon, когда выйдет версия (одним письмом с `letters-hq-lessons`, 18.12:
      `hq-lessons-batch-0411-letters-intercom-shipped`):
      `intercom reply hq-lessons-intercom --slug hq-lessons-intercom-shipped --done "…" --ball "…"`
      — версия и по каждому из пп. 6–10: лёг (§) / уже был (§) / не берём (почему)
- [x] см. Sidetrack #3 — указатель партии — см. побег об указателе в `letters-hq-lessons`
- [x] см. Sidetrack #4 — урок о напоминании на время — в правило «A wait longer than an hour»; кейс эвала; итог —
      `send echelon <slug> --reply-to ai-dev-plugins/intercom-reminder-at-time-rule`

## References

- Бриф не скопирован: в нём имена других агентов, корни их репозиториев и имена записей памяти, а
  этот репозиторий публичный (Critical Rule 7). Адрес: intercom-store, ящик `ai-dev-plugins`, slug
  `hq-lessons-intercom`, после разбора в `_done/`. Путь к своду echelon указан в письме.
