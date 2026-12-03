---
title: "intercom: мяч из письма-итога держится, когда на это письмо ушёл ответ"
slug: ball-answered-on-outcome-letter
description: "«Balls you hold» не называет мяч письма с reply-to, на которое получатель уже ответил"
status: ready
session-type: short-bug
created: 2026-11-20
last-updated: 2026-11-20
---

# intercom: мяч из письма-итога держится, когда на это письмо ушёл ответ

> Вырос из письма vdx 2026-11-21 (UTC) `ball-answered-on-outcome-letter`. Письмо пересказано, не скопировано; адрес —
> в DL #1. Заведён сессией intercom для основной сессии владельца: исправление меняет код intercom, а сессия intercom
> код не правит.

## Назначение

Строка старта «↪ Balls you hold…» (`intercom_held_balls`) называет мяч из забранного письма, пока дом проекта его не
держит. Одно из условий «держит» — «для брифа — ушёл его итог»: письмо от получателя отправителю, называющее slug
брифа. Условие проверяется **только для письма без `reply-to`**. У письма-итога `reply-to` есть, поэтому ответ на него
не засчитывается, и мяч называется на каждом старте, хотя получатель уже ответил.

Критерий успеха: письмо с мячом на получателе и с `reply-to` → получатель отвечает на него (`reply` или
`send --reply-to`) → «Balls you hold» и печать `pickup` этот мяч не называют. Бриф без `reply-to` ведёт себя как прежде.

## Текущая модель

- Дефект подтверждён по коду: `plugins/vdm/scripts/intercom-common.sh`, `_intercom_balls_left` →
  `_ic_flush_letter`, условие `[ "$currto" = "-" ]` перед `intercom_outcome_sent` (строка 2751 на vdm 2.85.0). На
  живом сторе — тоже (DL #1).
- Предложение vdx: засчитывать мяч, когда на письмо ушло письмо от получателя к отправителю с `reply-to` на него или с
  его slug в тексте, какого бы рода письмо с мячом ни было. `intercom_outcome_sent` уже ищет slug как целое слово во
  всех письмах получателя отправителю, а строка `reply-to: <отправитель>/<slug>` в конверте ответа — такое вхождение.
  Значит, исправление — снять условие на `currto`, без новой проверки (DL #2, не проверено прогоном).
- Ответ vdx не нужен до итога: «когда сделаете или решите не делать». У себя vdx закрыл этот мяч через `ball-home`.

## Decision Log <!-- crystal-lint: optional -->

### #1 / 2026-11-20 / Дефект есть: ответ на письмо-итог не засчитывается как удержание мяча

**Source:** assistant
**Basis:** observed
**Basis-detail:** письмо vdx в ящике этого проекта, стор intercom: `ai-dev-plugins/ball-answered-on-outcome-letter`
(после разбора — `_done/`), прочитано целиком 2026-11-20. Пересказ: старт сессии vdx 2026-11-21 (UTC) назвал мяч
«vdx — ответить: …» из нашего итога; ответ vdx на этот итог ушёл 2026-11-20 через `reply` с `reply-to` на него, и наша
сессия его забрала. Проверено в сторе: `vdx/_done/intercom-session-machine-limit-send-line-outcome-outcome.md` —
`from: ai-dev-plugins`, `reply-to: ai-dev-plugins/intercom-session-machine-limit-send-line-outcome`, пункт
`- [ ] vdx — ответить: …`; `ai-dev-plugins/_done/intercom-session-machine-limit-send-line-outcome-outcome-outcome.md` —
`from: vdx`, `reply-to: vdx/intercom-session-machine-limit-send-line-outcome-outcome`. В коде — условие
`[ "$currto" = "-" ]` в `_ic_flush_letter` (`plugins/vdm/scripts/intercom-common.sh:2751`, vdm 2.85.0). Сам вывод
строки старта у vdx не воспроизводился: vdx уже записал `ball-home:` в это письмо, и строка его больше не называет.
**Context:** vdx сообщил, что строка «Balls you hold» называет мяч, на который уже ушёл ответ, и предположил причину по
описанию в скиле («for a brief, when its outcome went back»).
**Why:** причина совпала с кодом: проверка «ответ ушёл» выполняется только для письма без `reply-to`, а письмо с мячом
было итогом. Ни текст пункта, ни slug письма в доме vdx не стояли, так что других путей засчитать мяч не было.
**Implication:** исправление — в `_intercom_balls_left`; заодно меняется печать мячей при `pickup`
(`intercom_letter_balls` идёт через ту же функцию) и фраза в SKILL.md.

### #2 / 2026-11-20 / Исправлять снятием условия на `reply-to`, не новой проверкой

**Source:** assistant
**Basis:** inferred
**Basis-detail:** выведено из чтения `intercom_outcome_sent` и `_intercom_mine_in` (`intercom-common.sh`, vdm 2.85.0):
ищется slug письма с границами `[^A-Za-z0-9._-]` во всех письмах получателя в ящике и архиве отправителя. Строка
`reply-to: vdx/<slug>` даёт вхождение (`/` перед slug, конец строки после). Slug ответа (`<slug>-outcome`) вхождением не
считается: после slug стоит `-`. Не проверено: прогоном на фикстуре и на живом архиве — сколько мячей писем-итогов
перестанет называться, и нет ли среди них таких, которые ответ не закрыл.
**Context:** вариант vdx — засчитывать ответ с `reply-to` на письмо или с его slug в тексте для письма любого рода.
Варианты: (a) снять условие `[ "$currto" = "-" ]`; (b) для писем с `reply-to` искать только `reply-to` на это письмо,
без упоминания slug в тексте.
**Why:** (a) — то же правило, что уже действует для брифа, где одно письмо закрывает несколько брифов, называя их slug
(«One answer closing several briefs» в SKILL.md). Разные правила для брифа и итога пришлось бы объяснять, а основания
различать их нет: мяч на получателе закрывается его ответом в обоих случаях. Цена та же, что у брифа: письмо, назвавшее
slug и не закрывшее мяч, засчитает его ложно; для брифа её приняли 2026-11-01 (кристалл `held-ball-after-pickup`).
**Implication:** код — одна строка; тест — фикстура `hl` с `reply-to` уже есть в `tests/intercom.test.sh`
(секция `held-ball-after-pickup`). Перед решением — замер на архиве этого проекта (Next actions).

## Sidetracks

## Next actions

- [ ] Красный тест в `tests/intercom.test.sh` (секция `held-ball-after-pickup`): письмо с `reply-to` и мячом на
      получателе → `pickup` → строка старта его называет → `reply` на него → не называет; бриф без `reply-to` — как
      прежде. RED проверять на сообщении, не на коде возврата, против копии `HEAD`. Набор коммитит в фикстуре —
      запускает владелец или фоновый прогон по правилу проекта
- [ ] Замер на архиве этого проекта до и после: какие мячи писем-итогов перестанут называться; каждый сверить с ответом,
      который его засчитал (DL #2 — `inferred`)
- [ ] Снять условие `[ "$currto" = "-" ]` в `_ic_flush_letter` (`plugins/vdm/scripts/intercom-common.sh`); поправить
      комментарий над `_intercom_balls_left`
- [ ] SKILL.md intercom, § Closing a brief with its outcome: «or, for a brief, when its outcome went back» → для любого
      письма, на которое ушёл ответ отправителю
- [ ] Версия vdm (PATCH), `marketplace.json`, `PROJECT_CHANGELOG.md`
- [ ] Outcome to `vdx`: intercom reply ball-answered-on-outcome-letter --done "<what was done>" --link <url> --ball "<who holds the ball — what ⏰ date>"

## References

- Письмо vdx: стор intercom, `ai-dev-plugins/_done/ball-answered-on-outcome-letter.md` — пересказано в DL #1, не
  скопировано: письмо другого агента, адрес вне репозитория.
- [[held-ball-after-pickup/workitem|held-ball-after-pickup]] — кристалл, который ввёл «Balls you hold» и правило
  «для брифа — ушёл итог».
- `plugins/vdm/skills/intercom/SKILL.md` → § Closing a brief with its outcome.
