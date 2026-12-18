---
title: "Чей это предмет: шаг в letters до выбора адресата, подсказка resolve/send и строка слоя — по команде echelon"
slug: letters-whose-topic-step
description: "Письмо или задача идут в штаб, чья это зона: шаг «чей предмет» в letters, ответ команды echelon в отказе resolve/send, команда в строке слоя"
status: ready
session-type: prd-prep
created: 2026-12-17
last-updated: 2026-12-17
---

# Чей это предмет: шаг в letters до выбора адресата, подсказка resolve/send и строка слоя — по команде echelon

> Заведён 17.12 сессией разбора ящика (шаг 1 очереди штаба `hq`) по письму штаба `hq` того же дня, пп. 1–3.
> П. 4 письма — в [[intercom-registry-write-guards/workitem|intercom-registry-write-guards]]. Письмо пересказано.

## Назначение

17.12 штаб одного рабочего направления написал черновик людям из зоны другого штаба. Правило слоя «a work system,
ticket or colleague goes to the HQ of its area» есть, а узнать, чья это тема, нечем. Владелец просит системное
решение. Разбор — у штаба `hq` (кристалл карты тем штабов). Карту тем и команду «чья тема» делает echelon; отдельного
поля в каталоге intercom не будет — по той же причине, что DL #2 [[intercom-agent-roles/workitem|intercom-agent-roles]].

Наша часть, когда команда echelon будет в main:

1. **`letters`** — до выбора адресата: чей это предмет? Чужой штаб — факты ему через intercom, у себя только ожидание
   итога. Сейчас § 5 разводит штаб и его руку, случая «штаб и другой штаб» там нет.
2. **`intercom resolve` и `send`** на неизвестное имя — добавить ответ этой команды к похожим агентам.
3. **Строка слоя** «goes to the HQ of its area» — назвать команду.

**Готово, когда:** все три стоят, версии вышли, штаб `hq` получил итог. Ранг в очереди — (б): ждёт команды echelon.

## Текущая модель

- Команды echelon «чья тема» в main ещё нет (по письму штаба 17.12); штаб сообщит, когда она будет.
- П. 3 — правка общего слоя правил: через `/vdm:learn`. Глубокий проход 17.12 её не брал: команды ещё нет
  ([[learn-install-and-deep-pass/workitem|learn-install-and-deep-pass]]).

## Sidetracks

Пока нет.

## Next actions

- [ ] Команда echelon «чья тема» вышла в main — when: письмо штаба `hq` или echelon о ней; check: ящик intercom и
      справка `echelon` в checkout слоя доступа (`intercom role access-layer --path`)
- [ ] `letters` § 5: шаг «чей это предмет» до выбора адресата, случай «штаб и другой штаб»
- [ ] `intercom resolve`/`send` на неизвестное имя: ответ команды echelon рядом с похожими агентами; красный тест;
      правка печатаемого — эвал (CLAUDE.md, правило 8)
- [ ] Строка слоя «goes to the HQ of its area» называет команду — через `/vdm:learn` или глубокий проход
- [ ] Версии vdm и vdm-comms, marketplace, `PROJECT_CHANGELOG.md`
- [ ] Итог штабу `hq`: `send <from: письма> <slug> --reply-to ai-dev-plugins/letters-whose-topic-step` — пп. 1–3, версии

## References

- Письмо `letters-whose-topic-step` (штаб `hq`, 17.12) — ящик intercom `ai-dev-plugins/_done/`, вне репозитория;
  закрыто 17.12 ответом «лёг сюда». Пересказано (CLAUDE.md, правило 7).
