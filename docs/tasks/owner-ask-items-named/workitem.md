---
title: "Просьба о слове владельца — пунктами с тем, что они делают, и ссылкой: правило слоя и проверка в конце хода"
slug: owner-ask-items-named
description: "Каждый пункт «ждёт твоего слова» несёт, что он делает, и ключ/URL/путь; Stop-проверка ловит голый ярлык"
status: ready
session-type: prd-prep
created: 2026-11-19
last-updated: 2026-11-22
relates-to:
  - "[[learn-install-and-deep-pass/workitem|learn-install-and-deep-pass]]"
  - "[[promise-watcher/workitem|promise-watcher]]"
  - "[[bare-ticket-number-in-reply/workitem|bare-ticket-number-in-reply]]"
---

# Просьба о слове владельца — пунктами с тем, что они делают, и ссылкой: правило слоя и проверка в конце хода

> Заведён сессией intercom 2026-11-19 по письму штаба от 2026-11-17 и ответу владельца на вопрос этого проекта. Код
> проверки — основной сессии; текст правила входит со следующим глубоким проходом слоя.

## Назначение

**Входящее.** Письмо штаба `hq` (рабочий проект) `labels-in-owner-asks`, 2026-11-17. Focused-сессия штаба в конце
каждого хода писала список «ждут твоего слова» ярлыками, придуманными в ней же («задача на <систему>», «ответ в ветку
<дата>», «правило <фамилии>»). Владелец вернулся на следующий день и не понял, о чём речь. Его слова, по письму: «При
чем тут задача на <систему> и о какой задаче речь - это я не понял». После объяснения: «Тебе бы сразу правильно
писать. И давайть ссылки. А не жонглировать словами. Не в первый раз такое. - сделай системный вывод на уровне всех
hq проектов.» (имя рабочей системы в цитате заменено; задача и люди не названы, Critical Rule 7).

Правило слоя «Name each thing by what it is, readable with nothing open» уже требует этого «above all in a
question» — и не сработало там, где нацелено: (1) пункт объяснён при первом упоминании и в следующих ходах ужат до
ярлыка; (2) путь к черновику стоял, но не говорил, что задача делает; (3) правило велит файл давать путём, «not a
link», а владелец просит ссылки.

**Вопрос владельцу и ответ.** Сессия intercom этого проекта 2026-11-17 спросила через штаб (`ask`), ставить ли новый
текст первого абзаца правила — и отдельно, заводить ли проверку в конце хода, с рекомендацией «пока без неё».
Ответ владельца: «Да, и завести проверку в конце хода» — `check` нашёл эти слова в транскрипте той сессии после
вопроса (сессия на второй машине, письмо `labels-in-owner-asks-ask-answer`).

**Цель.** (1) Текст правила — как в вопросе (ниже) — в слое. (2) Проверка на Stop: ответ, который просит слова или
подтверждения владельца, проверяется на пункты без URL, ключа или пути; без них — напоминание ассистенту до показа.

**Ограничения.** Слой — 8 973 из 9 000 байт (2026-11-19), текст добавляет ~238: без глубокого прохода он не войдёт.
Проверка — акт (конец хода), значит vdm, а не `vdx`. Ложные срабатывания дешевле повторного объяснения владельцу
(письмо), но цена хука — дефект (память «Gate cost is a defect»): без процесса на каждый пункт.

**Критерий успеха.** Текст стоит в слое; Stop-хук в vdm с red-тестом: ход с вопросом владельцу и голым ярлыком →
напоминание; с ключом и URL, с путём в code → тихо; ход без вопроса → тихо.

## Текущая модель

- **Текст, на который владелец сказал «да»** (из вопроса, дословно): «At every mention, repeats included, above all in
  a question or a list of what waits for the user's word, say what the thing is or does and what in it bears on the
  point: the user comes back after a break with nothing open, and a label you coined or its group (date, phase) names
  nothing. Its reference follows, to identify, not to explain: a ticket, MR, thread or page by key or title and URL,
  `the key rotation that logs everyone out (PROJ-663, <url>)`; a file by its path from the project root, in code,
  which the terminal makes a link; in an outgoing text, by its name.» Заменяет первый абзац правила «Name each thing by
  what it is, readable with nothing open». Глубокий проход может ужать слова, смысл — нет; при сомнении — вопрос
  владельцу.
- **Проверка** — не начата; место готово: вторая функция `reply-check.py` ([[bare-ticket-number-in-reply/workitem|bare-ticket-number-in-reply]] DL #3). Ближайший родственник по механике — Stop-хук `crystal-grow-nudge.sh` (считает вопросы
  владельцу в ответе) и кристалл [[promise-watcher/workitem|promise-watcher]] (сторож обещаний в разговоре): признак
  «ответ просит слова владельца» и счёт вопросов, вероятно, общие — не сверял. С 2026-11-22 у той же Stop-точки и
  того же правила слоя второй кристалл — [[bare-ticket-number-in-reply/workitem|bare-ticket-number-in-reply]]
  (голый номер задачи, когда ключ уже назван); один хук на оба признака или два — решить при реализации первого.

## Decision Log

### #1 / 2026-11-19 / Обе части приняты словом владельца; текст ждёт прохода, проверка — основной сессии

**Source:** user
**Basis:** user-stated
**Basis-detail:** ответ `labels-in-owner-asks-ask-answer` (ящик intercom `ai-dev-plugins/`, после разбора — `_done/`),
поле `owner-word: "Да, и завести проверку в конце хода"`; `intercom check` 2026-11-19 вывел «🗣 … found in what they
typed there after the question». Письмо вопроса лежит в `_done/` ящика штаба, slug `labels-in-owner-asks-ask`.
Исходное письмо штаба пересказано, не скопировано (Critical Rule 7).
**Context:** вопрос давал четыре варианта: ставить как есть; ставить и завести проверку; другими словами; нет.
Рекомендация вопроса была — без проверки, пока ошибка не повторится после правки текста.
**Why:** владелец выбрал второй вариант — против рекомендации, значит проверка нужна сейчас, а не «если повторится».
**Implication:** два пункта: текст — с глубоким проходом ([[learn-install-and-deep-pass/workitem|learn-install-and-deep-pass]]),
хук — здесь. Итог штабу — после обоих.

## Sidetracks

## Next actions

- [x] Текст правила — в глубоком проходе слоя ([[learn-install-and-deep-pass/workitem|learn-install-and-deep-pass]]);
      после установки сверить, что смысл абзаца из «Текущей модели» на месте — 17.12: на месте; выпал пример с ключом
      задачи, «nothing open» ушло в заголовок правила
- [ ] Stop-хук в vdm: ответ с вопросом или просьбой о слове владельца → пункты без URL, ключа или пути в code →
      напоминание через `additionalContext`; признак вопроса — сверить с `crystal-grow-nudge.sh` и `promise-watcher`.
      Red-тест: голый ярлык → напоминание; ключ+URL или путь → тихо; без вопроса → тихо. Цена — без процесса на пункт
- [ ] Версия vdm, marketplace, `PROJECT_CHANGELOG.md`, дрейф `docs/model/suite.md`
- [ ] Outcome to the HQ: intercom reply labels-in-owner-asks --done "<текст правила в слое, хук — версия vdm>" --link <коммит> --ball "<штаб> — указатель в своей памяти"

## References

- Письма — в `~/.claude/vdm/intercom/ai-dev-plugins/_done/`: `labels-in-owner-asks.md`,
  `labels-in-owner-asks-ask-answer.md`; вопрос — `_done/` ящика штаба, `labels-in-owner-asks-ask.md`.
