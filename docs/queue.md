# Очередь кристаллов ai-dev-plugins

Порядок живых кристаллов (`ready`, `in-progress`) этого репозитория. С 17.12 очередь держит штаб `hq` и сам
запускает шаги — фокус-сессии, по одной на дерево. Файл составлен шагом 1 очереди 17.12; ранги и даты меняет штаб,
шаг, взявший кристалл, отмечает это здесь же.

Ранги, по убыванию:

- **(а)** дефект, который сейчас теряет или дублирует письма либо сессии;
- **(б)** то, чего другие ждут с датой;
- **(в)** партия уроков штабов 04.11 — места назначил штаб (шаги 2–5, 18–23.12);
- **(г)** всё остальное: сначала дефекты, потом новое поведение.

Колонки: что делает кристалл; кто ждёт и к какой дате (⏰ — срок в кристалле, «без даты» — итог обещан, срока нет);
размер — шагов очереди; нужен ли владелец и для чего. Кто ждёт — ролью, как в самих кристаллах (CLAUDE.md, правило 7).

## (а) Теряет или дублирует письма и сессии

| № | Кристалл | Что делает | Кто ждёт, к какой дате | Размер | Владелец |
|---|---|---|---|---|---|
| 1 | `intercom-work-list-and-deferral` | Письмо к сроку будит одну машину, а не обе; письмо программы — работа, а не записка (побеги #2–#4) | `hq` (07.12: две машины сделали одну работу, 8 писем отозваны руками), агент рабочего проекта, echelon — без даты. Шаги этой очереди штаб будит письмами к сроку | 2+ (сторона echelon — его watch) | нет |
| 2 | `intercom-take-race` | Из двух сессий, взявших письмо с двух машин, работает одна; `check` не выдаёт письмо, чья отметка `taken:` ещё едет | `program`, отправитель брифа, `hq` — без даты | 2+ | нет |
| 3 | `intercom-hq-wakes-focused` | Окно в 15 минут не держит ответ на письмо с `waits:`, письмо по теме и сессию, запущенную агентом без владельца. **Шаг 1а, 17.12 (vdm 2.95.0):** `waits:` и сессия агента сделаны; открыты DL #1 (владелец печатал в другой сессии) и побеги #1–#2 | пилотный проект, `hq` (04.12: 56 мин простоя), echelon — без даты | 1–2 (с эвалом) | нет |
| 4 | `intercom-session-start-counts-as-user-turn` | Первый ход сессии, запущенной с промптом, не считается ходом владельца при выборе, кого будить. **Шаг 1а, 17.12 (vdm 2.95.0):** сделано для сессии, запущенной агентом; открыты побеги #1–#2 | отправитель брифа — без даты | 1 | нет |
| 5 | `intercom-wake-bypasses-send` | Вывод `send`/`answer`, устойчивый к фильтру (`staged message`, `📮` с командой); focused-сессия не разбирает чужую побудку; «взять некому». **Шаг 1а, 17.12 (vdm 2.95.0):** дыра 1 сделана; дыры 2–3 ждут brainstorm | `program`, агент контента, echelon (5 писем: 344 обрезанных отправки, слово владельца отказано), автор брифа — без даты | 1 (дыра 1) + 1–2 (дыры 2–3) | да — brainstorm по дырам 2–3 |
| 6 | `intercom-continuation-seen` | Продолжение письма видно при `take` и посреди хода сессии intercom | `hq` (2 письма: два черновика одного письма 17.11, шаг 17.12 запущен до продолжения) — без даты | 1–2 | нет |
| 7 | `intercom-topic-other-machine` | Письмо на теме focused-сессии другой машины — её, а не сессии intercom этой | никто извне | 1 | нет |
| 8 | `letter-back-after-archive` | Письмо из `_done/`, вернувшееся синхронизацией, не выглядит новым; мяч — по настоящему слагу | echelon — без даты | 1 | нет |
| 8а | `bash-kill-guard` | Отказ `pkill`/`killall` с ключом после шаблона: на macOS это второй шаблон, 17.12 он погасил около 30 вкладок и трёх живых агентов | агент машин; шаг 22.12, фокус-сессией, запускает штаб | 1–2 | нет |

## (б) Ждут с датой

| № | Кристалл | Что делает | Кто ждёт, к какой дате | Размер | Владелец |
|---|---|---|---|---|---|
| 9 | `comms-letter-file-reader` | Читатель файла письма одним вызовом: адресаты, тема, текст, вложения | echelon ⏰ 24.11 — просрочено | 1–2 | нет |
| 10 | `comms-attachments-from-paperclip` | 📎 — источник вложений письма; `attachments:` и wikilink сверяются на диске | echelon ⏰ 24.11 — просрочено, вместе с № 9 | 1–2 | нет |
| 11 | `people-away-format` | Поле отсутствий с датами в `people/` для проверки даты у echelon | echelon ⏰ 09.12 — просрочено | 1 | нет |
| 12 | `outgoing-text-markup` | Ловит Markdown под чертой черновика для канала, который разметку не показывает | агент проекта, второй итог ⏰ 19.11 — просрочено | 1 | нет |
| 13 | `comms-thread-contract` | Нити и верёвки — публичное ядро vdm-comms; с 17.12 и разбор полей строки (побег #2) | echelon — итог `thread-contract-result`; пересмотр брифа `vdx` ⏰ 14.12 — просрочен; штаб направления — без даты | 2+ | да — grill с 12.11, по вопросу |
| 14 | `date-check` | Публичный слой сверки названной даты с праздниками, занятостью, отсутствиями | владелец — список стройки обещан 25.11; `program` — замена их скрипта | 2+ | да — brainstorm, список |
| 15 | `pending-question-marker` | Форма показа ждущего вопроса владельцу: правило и Stop-проверка | `program` — решение формы ⏰ 27.12, по данным месяца у штаба | 1–2 | нет |
| 16 | `letters-whose-topic-step` | Шаг «чей это предмет» в `letters`, ответ команды echelon в `resolve`/`send`, строка слоя | `hq` — когда команда echelon будет в main | 1 после команды | нет |

## (в) Партия уроков штабов 04.11 — места штаба

| № | Кристалл | Что делает | Кто ждёт, к какой дате | Размер | Владелец |
|---|---|---|---|---|---|
| 17 | `letters-hq-lessons` | Уроки штабов о письмах, этикете чужого трекера и брифах агентам — в `letters`. **Шаг 2, 18.12 (vdm-comms 0.47.0):** 24 урока легли, 9 уже были, итог ушёл echelon и агенту заметок. Остаток: пометка «(hypothetical question)» ждёт слова владельца; 1.15 и `axes` 11 — в шаге 3 (`meetings-parse-section`); 4.4 — в шаге 5 (`hq-lessons-core`); 1.8 — `whatsup` echelon | агент заметок — ⏰ 23.12, «(hypothetical question)» | 1 (сделан) | да — «(hypothetical question)», вопрос у `hq` |
| 18 | `intercom-hq-lessons` | Уроки штабов об intercom — в SKILL intercom, с эвалом. **Шаг 2, 18.12 (vdm 2.98.0): закрыт.** 4.8, письмо, заменяющее прошлые, и напоминание на время легли (эвал `reminder-at-time`: 0/3 → 3/3); 4.6, 4.7, 4.9, 4.10 уже были; побег #1 — № 34 | — | — | нет |
| 19 | `meetings-parse-section` | Раздел «Разбор встречи» в `meetings`: контракт делегирования субагенту | echelon; шаг 3, 21.12 | 1 | по урокам, если спорные |
| 20 | `learn-install-and-deep-pass` | **17.12 сделано:** `learn` ставит без «ставить?» (vdm 2.96.0); слой идёт двумя выводами хука, бюджет 12 000 (2.97.0, слово владельца); глубокий проход установлен — 10 059 байт, 17 правил, 11 уроков; итоги девяти отправителям ушли. Остаток — строка в `meetings` — перенесён в № 19 | — | — | нет |
| 21 | `hq-lessons-core` | **17.12, vdm 2.96.0:** урок штаба с навыком-хозяином — хозяину в тот же ход. Осталось: файл фактов о владельце, два случая к слою, проход по старой памяти, дата ретро | echelon; шаги 4–5, 22–23.12 | 2 | нет: «install?» с vdm 2.96.0 не спрашивают |

## (г) Остальное

Дефекты — первыми: сначала те, что теряют коммиты и строки, потом intercom, потом хуки и проверки.

| № | Кристалл | Что делает | Кто ждёт, к какой дате | Размер | Владелец |
|---|---|---|---|---|---|
| 22 | `git-guard-commit-drops-head-lines` | Решить, нужны ли ворота на коммит, снимающий строки HEAD из файла, который только дописывается | автор случая (агент контента) — без даты | 1 | нет |
| 23 | `git-guard-worktree-sync-conflict` | Подготовка коммита называет копию `*.sync-conflict-*` рядом с коммитимым путём и отказывает | агент машин, `executor`, echelon — без даты | 2+ | нет |
| 24 | `git-guard-prepare-scope-race` | `housekeep` соседней сессии не сносит только что созданный каталог этой | echelon, `hq`, `program` — без даты | 1 | нет |
| 25 | `git-guard-commit-off-branch` | Отличает «строку не запускали» от «коммит вне ветки», проверяет копию ссылки | echelon — без даты | 2 | нет |
| 26 | `git-guard-line-other-machine` | Строка со второй машины коммитит те же пути или называет машину подготовки | echelon — без даты | 1 | нет |
| 27 | `git-guard-staged-neighbour-sweep` | Сверяет индекс по путям строки с подготовкой | агент хранилища заметок — без даты | 1–2 | да, если форма A меняет правило ждущей строки |
| 28 | `git-guard-shared-tree-discards` | Решает, останавливать ли `git stash` и сброс дерева при живой соседней сессии | `program` — пересмотр у штаба 14.12 прошёл | 1 | нет |
| 29 | `intercom-reply-own-project-session` | `send` пишет `from-session` письму своему проекту; `reply` на него отвечает, а не отказывает | echelon, проект второго случая — без даты | 2 | нет |
| 30 | `intercom-send-for-session` | `send --for-session` пишет поле по ключу, с проверкой id | echelon — без даты | 1 | нет |
| 31 | `intercom-ask-route-and-withdraw` | `ask` спрашивает там, где владелец; снятие вопроса; письмо в цепочку; с 17.12 — вопрос по находке в HQ получателя, повторяемый `--word` | echelon, штаб направления — без даты | 2+ | нет |
| 32 | `intercom-registry-write-guards` | `describe` с именем агента и `--help` не переписывают описание; регистрация не пишет пустой путь | echelon (2 письма), `hq` (п. 4) — без даты | 1 | нет |
| 33 | `intercom-release-own-mark` | Откат своего `take` проходит всегда | echelon, `program` — без даты | 1 | нет |
| 34 | `intercom-reply-own-ball-by-slug` | Свой мяч в `reply` сверяется по slug письма, как в `pickup` | никто извне | 1 | нет |
| 35 | `ball-answered-on-outcome-letter` | «Balls you hold» не называет мяч письма, на которое уже ответили | `vdx` — без даты | 1 | нет |
| 36 | `letter-named-by-path` | Сторож мячей принимает путь к письму как его имя | `hq` — без даты | 1 | нет |
| 37 | `printf-pipe-write-error` | Убрать `printf` в трубу с ранним выходом; «ничего» — не мяч | агент машин — без даты | 1 | нет |
| 38 | `git-guard-stop-relayed-line` | Stop-проверка не повторяет «чужая строка» на живую строку, переданную владельцу намеренно | штаб направления — без даты | 1 | нет |
| 39 | `git-guard-short-call-tombstone` | Короткий вызов на выходе оставляет заглушку с причиной | штаб проекта (второй итог) — без даты | 1 | нет |
| 40 | `git-guard-helper-path-unmounted` | Хук и отказ печатают абсолютный путь своей версии helper'а | агент хранилища заметок, echelon, ещё два агента — без даты | 1–2 | нет |
| 41 | `git-guard-prepare-unchanged-path` | Названный путь без изменений отказывает до подготовки | автор брифа — без даты | 1 | нет |
| 42 | `git-guard-verify-quadratic` | Сверка путей прошлого коммита без попарного перебора | агент сайта — без даты | 1 | нет |
| 43 | `git-guard-fallback-dotted-word` | `_mentions()` не читает `git.<домен>` и `.push(` как `git push` | агент сайта — без даты | 1 | нет |
| 44 | `git-guard-subject-quotes` | Примеры `git-guard-prepare` — тема в одинарных кавычках | агент сайта — без даты | 1 | нет |
| 45 | `git-guard-push-without-remote` | Строка про push — только когда есть куда пушить | агент хранилища заметок — без даты | 1 | нет |
| 46 | `git-guard-author-ident-check` | Отказ в строке коммита, когда git не знает автора | echelon — без даты | 1 | нет |
| 47 | `git-guard-withdraw-waiting-line` | `git-guard-prepare --withdraw`: снять ждущую строку, индекс не трогать | отправитель, echelon — без даты | 1 | нет |
| 48 | `git-guard-line-wait-step` | Шаг ожидания ветки другой машины в строке git-guard | echelon — без даты | 1 | нет |
| 49 | `crystal-lint-bash-false-change` | Хук на командах только для чтения не тревожит ложно | отправитель брифа — без даты | 1–2 | нет |
| 50 | `crystal-lint-orphans-unversioned-workitem` | Побеги без чекбокса сравниваются с прежним файлом, когда в HEAD его нет | агент демо-проекта — без даты | 1 | нет |
| 51 | `crystal-roots-git-excluded` | **Сделано 17.12 (vdm 2.95.1, vdm-git 2.33.1)** — кристаллы, исключённые из git, видны. Взят вне очереди: в этот день исключения попросили у всех проектов, пришло ещё три письма | четыре проекта — итоги 17.12 | — | нет |
| 52 | `orphan-guard-wikilinks` | `find_hooks` принимает wiki-ссылки `[[path]]` | `program` — без даты | 1 | нет |
| 53 | `session-start-hook-budget` | Вывод хука кристаллов на старте — ниже порога харнесса, сигналы первыми | echelon — без даты | 1 | нет |
| 54 | `shell-dollar-in-double-quotes` | Примеры учат одинарным кавычкам; решить общий гейт на `$<цифра>` | агент контента сайта — без даты | 1 | нет |
| 55 | `tooling-false-signals` | Ложная тревога docs-pairs на `--json`, ложная подсказка `reply` у `pickup` | никто извне | 1 | нет |
| 56 | `comms-sent-proof-snapshot-lag` | Подтверждать отправку, которую снимок почты ещё не видел | отправитель — без даты | 1 + бриф echelon | нет |
| 57 | `meetings-speaker-not-participant` | Предупреждать, когда протокол приписывает слова отсутствовавшему | штаб — без даты | 1 | нет |
| 58 | `vdm-store-unreachable` | Недоступное хранилище vdm называть недоступным, а не пустым | агент машин — без даты | 1 | нет |
| 59 | `wrap-focused-start` | `wrap` отдаёт для focused-сессии одну строку `vdx ai … --focused` | `program` — без даты | 1 | нет |
| 60 | `git-commit-privilege` | Принцип права на commit по агентам; форма строки со списком | четыре письма; наш пересмотр ⏰ 22.12 | 2+ | да — пересмотр стратегии |
| 61 | `notes-ride-unnamed-commit` | Записки ждут коммита, только если его можно назвать; с 17.12 — замер агента машин о почтовых сессиях | отправитель, агент машин — без даты | 1–2 | нет |
| 62 | `letter-versions` | Черновик и правки владельца сохраняются при записи; с 17.12 — перенос правки из почтовой копии | echelon, агент хранилища заметок — без даты | 2 | да — перезапуск старых сессий |
| 63 | `letters-mail-over-meetings` | Письмо — основной канал, встреча — с ответившим | echelon — без даты | 1 | нет |
| 64 | `wrap-skill` | Скилл проверки перед `/clear` | отправитель, echelon — без даты; ждёт живого прогона | 1–2 | да — живой прогон `--clear` |
| 65 | `crystal-entry-point` | Кристалл говорит, с чего за него браться | `hq` — без даты | 2 | нет |
| 66 | `crystal-connectivity` | Открытые пункты кристаллов не копятся неработой | отправитель — без даты | 2+ | да — brainstorm механизма |
| 67 | `crystal-freeze-at-push-mode` | Режим: записка в чужом репозитории финальна в последнем push MR | агент пилотного проекта — без даты | 2+ | да — brainstorm по 6 вопросам |
| 68 | `focused-close-verdict` | Конец работы по теме: можно ли закрывать, чей каждый остаток | echelon — без даты | 1–2 | нет |
| 69 | `hq-wrap-always-ready` | В HQ-сессии ничего не держится только сессией | `program` — без даты | 1 | нет |
| 70 | `wrap-before-compaction` | Что из `wrap` делать при сжатии в простое | `vdx` — без даты | 2 | нет |
| 71 | `wrap-phrase-held-by-pending` | Шаг 4 `wrap`: висяки с датой — одна строка вместо фразы | отправитель — без даты | 1 | нет |
| 72 | `owner-ask-items-named` | Пункт «ждёт твоего слова» несёт ключ, URL или путь; Stop-проверка | `hq` — без даты; текст ждёт места в слое (№ 20) | 1 | нет |
| 73 | `bare-ticket-number-in-reply` | Stop-проверка ловит номер задачи без ключа | `hq` — без даты | 1 | нет |
| 74 | `promise-watcher` | Напомнить, когда обещание прозвучало, а в файл верёвки не записано | echelon — без даты | 1–2 | нет |
| 75 | `pending-hand-over-on-close` | При закрытии пункта с `→ отдать:` напомнить отдать ответ | `hq` — без даты | 1 | нет |
| 76 | `filed-ticket-open-line` | Линтер висяков ловит заведённую задачу без открытой строки | отправитель брифа — без даты | 1 | нет |
| 77 | `series-queue-deferral-count` | Тема очереди серии, отложенная N раз, не идёт на встречу — сигнал | `command-center` — без даты | 1 | нет |
| 78 | `meetings-cancelled-not-held` | Признак отмены встречи для `pending` | отправитель брифа — без даты | 1 | нет |
| 79 | `meetings-pitch-block-and-their-agenda` | Блок обновления в `pitch.md`, `agenda.md` чужой встречи; с 17.12 — `presence: attend \| read` | echelon, штаб направления — без даты | 2 | нет |
| 80 | `draft-letter-session-field` | `comms-new.py` пишет `session:` в шапку черновика | `program` — без даты | 1 | нет |
| 81 | `comms-initiative-letter` | Письмо, которого не просили, — файлом с `initiative:` и видно в `pending` | `program` — без даты | 1–2 | нет |
| 82 | `two-stage-letter` | Черновик несёт сухую суть для одобрения и письмо по ней | `program` — без даты | 1–2 | нет |
| 83 | `owner-text-drafted-by` | Черновик несёт `drafted-by:`; текст в канале владельца — не его слово, пока не сверено | echelon — без даты | 1 | нет |
| 84 | `letters-claim-boundary` | Вычитка снимает срок и обещание, а границу измеренного оставляет | штаб, echelon — без даты | 1 | нет |
| 85 | `letters-discussed-text-draft` | Без лишнего вопроса перед черновиком, когда текст обсуждён | штаб — без даты | 1 | да — утвердить формулировку |
| 86 | `letters-greeting-continuation` | Приветствие по последнему контакту сторон | `hq` — без даты | 1 | нет |
| 87 | `letters-recipient-tone` | Вежливость без давления сроками | отправитель — без даты | 1 | нет |
| 88 | `letters-sides-by-name` | Сторона — система или команда, не местоимение; с 17.12 — проверка «мы» в черновике | штаб направления (2 письма) — без даты | 1–2 | нет |
| 89 | `letters-soft-disagreement-exec-sends` | Смягчить глаголы позиции; письмо exec отправляет владелец сам | два HQ — без даты | 1 | нет |
| 90 | `letters-thread-ref-and-next-moves` | Письмо выше — без даты; перед договорённостью — ходы адресата | `hq` — без даты | 1 | нет |
| 91 | `letters-to-cc-by-ask` | Правило адресатов и предупреждение «Кому без просьбы» | штаб направления, `program` — без даты | 1 | нет |
| 92 | `letters-chat-mention` | Адресат в групповом чате — настоящим упоминанием | штаб направления — без даты | 1 | нет |
| 93 | `flyer-image-generation` | Метод доводки флаера моделью картинок | `program` — без даты | 1 | да — генерация в чате |

## Предложение: в `dormant`

Никто не ждёт итога, и это не дефект. Решает штаб; сам не переводил.

**17.12, шаг 1а:** по решению штаба № 94–96 переведены в `dormant` (причина — в Decision Log каждого). № 97–100
остаются `in-progress`: их живые проверки ждут события, а пункт `when:` видно на старте сессии только у `in-progress`.

| № | Кристалл | Почему |
|---|---|---|
| 94 | `vdm-comms-mail` | С 21.09 без движения; итога никто не ждёт. Отправленное и входящие с тех пор снимает слой доступа (сверка `sent:` по снимку почты). |
| 95 | `vdm-work-skill` | Бриф 28.09, итога в открытых пунктах нет. Мысль «повторяемая процедура — один скилл» стоит в общем слое правил. |
| 96 | `sent-dated-early-fixtures` | Один пункт — трассы кейса эвала для бесплатного пересчёта; нужен только при следующей правке его грейдеров. |
| 97 | `hq-session-active` | Осталась живая проверка по событию и побег по её итогу. |
| 98 | `hq-session-quiet` | Остался живой прогон `--hq` с обратной связью владельца. |
| 99 | `intercom-owner-step-and-own-arrival` | Осталась живая проверка первого настоящего случая. |
| 100 | `intercom-stale-mention` | Остался живой случай. |

Для № 97–100 — оговорка: у `dormant` пункт `when:` на старте сессии не показывается, а у `in-progress` показывается.
Перевод снимает с них 4 из 18 нарушений одиночки `in-progress`, но живую проверку тогда держит только сам файл.

## Не в счёте

- `draft`: `advisory-hook-cost`, `obsidian-hygiene-plugin`; `blocked`: `gitlab-secrets-skill`. Пять уже `dormant`.

## Ящик 17.12 — куда легло

Письма — в ящике intercom `ai-dev-plugins/_done/`, вне репозитория; здесь их slug.

- `intercom-wake-bypasses-send` ← `intercom-send-staged-line-last`, `…-case-0812`, `…-case-1712`,
  `intercom-answer-start-line-filtered`
- `intercom-hq-wakes-focused` ← `reply-waits-wake`, `answer-many-words-and-topic-detached` (п. 2)
- `intercom-ask-route-and-withdraw` ← `ask-goes-to-subject-hq`, `answer-many-words-and-topic-detached` (п. 1)
- `intercom-work-list-and-deferral` ← `scheduled-letter-wakes-both-machines` (п. 1), `wake-at-letter-started-on-wrong-machine`,
  `send-unattended-program-letter`
- `intercom-take-race` ← `scheduled-letter-wakes-both-machines` (пп. 2–3)
- `intercom-continuation-seen` ← `intercom-continuation-arrives-mid-turn`
- `learn-install-and-deep-pass` ← `rules-deep-pass-due-2026-12-04`, `rules-deep-pass-due-2026-12-05`,
  `rules-file-link-in-obsidian`, `rules-uncollected-first-line`, `lists-vs-paragraphs-shared-rule`
- `comms-thread-contract` ← `pending-line-double-due`, `vdm-comms-duplicate-field-first-wins`, `vdm-comms-knot-lost-two-forms`
- `letters-sides-by-name` ← `collective-we-in-outgoing`
- `letter-versions` ← `vdm-comms-owner-edit-carryback-2026-12-17`
- `meetings-pitch-block-and-their-agenda` ← `meeting-presence-attend-read`
- `git-guard-prepare-scope-race` ← `vdm-git-prepare-housekeep-race`
- `git-guard-commit-drops-head-lines` ← `git-guard-commit-drops-head-lines-outcome-outcome`
- `notes-ride-unnamed-commit` ← `mail-session-notes-uncommitted`
- `letters-hq-lessons` ← `hq-lesson-rule-example-placeholder`; указатель партии ← `hq-lessons-batch-0411-start`,
  `…-correction` (указатель и в `intercom-hq-lessons`, `hq-lessons-core`, `meetings-parse-section`)
- `intercom-hq-lessons` ← `intercom-reminder-at-time-rule`
- новые: `intercom-registry-write-guards` ← `intercom-describe-writes-own`, `intercom-registry-empty-path`,
  `letters-whose-topic-step` (п. 4); `letters-whose-topic-step` ← то же письмо (пп. 1–3);
  `git-guard-stop-relayed-line`, `letters-chat-mention` ← одноимённые письма
- сняты без кристалла: `after-send-week-20261207`, `after-send-week-20261214` (сводки echelon),
  `docs-pairs-analysis-outcome-outcome-outcome` (мяч у штаба), `echelon-keylink-hook-markdown-channels-body` (правила
  линтера, которое рассчитывает на пару хука, нет: `markdown-channels` читает только проверка переносов)
- `hq-lessons-in-turn-2026-12-17` взято второй сессией 17.12: → `hq-lessons-core` (Sidetrack #2) и `letters-hq-lessons`
  (Sidetrack #4); порядок уроков — слово владельца на вопрос echelon
- вторая сессия 17.12: `crystal-roots-git-excluded` ← `crystal-lint-bash-hook-ignored-workitem`,
  `crystal-lint-exclude-second-case`, `crystal-roots-blind-to-excluded-tasks` (сделано); `intercom-take-race` ←
  `take-race-double-work-1217`, `intercom-two-machines-one-inbox`; `git-guard-stop-relayed-line` ←
  `guard-stop-foreign-line-false-alarm`; новый `bash-kill-guard` ← `pkill-flag-after-pattern-guard`
