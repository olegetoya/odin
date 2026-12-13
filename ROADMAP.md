# ODIN · Этапы реализации

| Этап | Результат и условие готовности |
| --- | --- |
| Foundation | Общий Flutter-клиент, навигация, Obsidian, изоляция профилей и начальная схема Drift. Проверки зафиксированы в PROGRESS.md. |
| Calendar & Tasks — готово | Today и месячный календарь работают с SQLite. Редактор, порядок, история и Undo. Миграция v2 и атомарная запись локального outbox проверены. |
| Trackers & Habits — готово | Типизированные трекеры, архив и история, ввод в Today и Calendar, недельные цели, стрики и защита истории привычек. Drift v3 и сохранение фактов с outbox. |
| Calendar / Trackers, decision 12 | Month and task agenda, historical tracker entry and editable History, shared date mask and repeating-task scopes. [Revision 2](odin-spec/calendar-trackers/PROMPT.md). |
| Daily Review & Weekly Planning — готово | Daily Review и Quick check-in, сохранение черновиков, статусы и consistency из истории, Welcome back, недельная сводка и планировщик обычных дневных задач. Предпочтения и временные окна готовы для будущей доставки. |
| UX Refinement I — готово | Общий выбор даты, форматы дат и времени, Unicode, отметки и ввод трекеров, миграция v5, недельный прогресс, Undo и прокрутка. |
| UX Refinement II — готово | Нативный минимум и восстановление окна Windows, компактный Today и сохраняемая адаптивная сетка. |
| UX Refinement III — готово | Интерфейс привычек, динамические стрики, датированные режимы отчётов, Late review cutoff, Streak Freeze и ODIN Blink. |
| Insights & Statistics — готово | Показатели по задачам, привычкам и историческим отчётам, периоды, Activity Board, графики, наблюдения и закрепление аналитики на Today. SQLite v8. |
| Dashboard & Interface Refinement — готово | Платформенные стандарты Today, единые интерактивные карточки трекеров, нативная рамка Windows и упрощённые графики задач. |
| Insights Redesign | Overview и Explore, персональные виджеты, локальные раскладки, закрепления Today и вычисляемые источники. Подробности и результаты проверок в PROGRESS.md. |
| Task Planner Redesign — готово | Интервалы задач и предупреждения о пересечениях, версии серий и исключения, Calendar Range, атомарное планирование и независимый Streak Freeze. Миграции SQLite v9/v10 и проверки в PROGRESS.md. |
| Task & Tracker Polish — готово | Единый Repeat в Calendar Range, Undo серий, прямой ввод и очистка значений, миграция Boolean в SQLite v11, стили отметок и общие кнопки Freeze. |
| Adaptive Layout & Settings — готово | Адаптивные парные панели, стабильная сетка Calendar и детали периода, Scheduled Streak Freeze, компактные Settings и закреплённый заголовок Android. |
| Insights Widget UX — готово | Галерея с быстрым добавлением, простой редактор, независимые аналитические цели, длинные периоды и проверка совместимости SQLite. ТЗ и референсы в [ODIN-Insights-UX.md](odin-spec/ODIN-Insights-UX.md), результаты в PROGRESS.md. |
| Insights Gallery Cleanup — готово | Пять панелей Overview, компактная галерея с вложенными пресетами и обратимое размещение виджетов. Проверки в PROGRESS.md. |
| Insights Widget Settings & Templates | Настройки сохранённых виджетов, 23 пресета, исторический Limit, множественный Period comparison, общий tooltip и SQLite v12. Проверки в PROGRESS.md. |
| Statistics & Goals | Statistics с шестью визуализациями и 22 пресетами, отдельные Goals с 20 шаблонами, закреплениями Today и архивом. SQLite v14. [Требования](odin-spec/ODIN-Statistics-and-Goals.md). |
| Interface Unification & Simplification | Общие заголовки и Customize, компактный Calendar, полноширинные Trackers и Goals, упрощённые галереи и единый выбор времени. [Требования](odin-spec/ODIN-Interface-Unification-and-Simplification.md). |
| Interface Refinement | Компактные закреплённые заголовки, общий архив и порядок списков, уточнение редакторов, Calendar Customize и полноширинный период Statistics. |
| Entity Management & UI Polish | Единый ввод времени и прогресс, меню сущностей, управление закреплениями Today, история архивирования и атомарное удаление. SQLite v16. |
| Interaction Refinement & Mobile UX | Set time и Duration, равная высота Bar и Ring, диапазоны через месяцы, зеркальные заголовки, Android Live preview, создание с Undo и закрепление действий сворачивания. [Interaction Refinement & Mobile UX](odin-spec/ODIN-Interaction-Refinement-and-Mobile-UX.md) |
| Refinement 01–10, Stage 1 | Общие карточки Time и Duration, платформенные редакторы, секундомер с восстановлением и Undo, актуальные версии лимитов и норм. SQLite v17. [Требования Stage 1](odin-spec/refinement-01-10/prompts/01-trackers.md). |
| Refinement 01–10, Stage 2 | Statistics объединяет Goals и статистические виджеты. Компактные шаблоны целей, пакетное создание с Undo, геометрия Ring и единые кнопки раскрытия. [Требования Stage 2](odin-spec/refinement-01-10/prompts/02-analytics.md). |
| Refinement 01–10, Stage 3 | Масштаб интерфейса в Appearance, адаптивная компоновка и локальное сохранение. Windows 75–150%, Android 100–105%, шаг 5%. [Требования Stage 3](odin-spec/refinement-01-10/prompts/03-scale.md). |
| Refinement 01?10, Stage 4 | Dark ? Light, ?????? ??? ????????, ???????? Custom ? ?????????? ??????. Android ?????????? ????????? ???????. [?????????? Stage 4](odin-spec/refinement-01-10/prompts/04-appearance.md). |
| Dashboard Layout Editor — будущий этап | Предсказуемое перемещение карточек разных размеров, предпросмотр размещения, понятные зоны вставки и стабильная геометрия соседних карточек. Согласованное перетаскивание и изменение размеров, независимые адаптивные раскладки Windows и Android. |
| Platform Integration | Android home-screen widgets. Выбор сохранённого аналитического виджета при добавлении, компактные размеры, обновление при изменении фактов, фактическое время обновления и переход по deep link в ODIN. Начать с Metric, Goal progress и компактных трендов или тепловых карт. Предусмотреть явное согласие на вывод данных и настройки приватности. |
| Синхронизация и интеграции | Зашифрованные операции GitHub, резервная копия, проверенное восстановление и конфликты. Затем уведомления Echo/Silent, Android permissions, Windows tray и автозапуск. Проверить на POCO и двух автономных клиентах. |
| Progression | Детерминированные XP, рекорды, итоги и Wrapped. Перед начислениями согласовать Perfect week и применимость защиты привычек. |
| Поставка | Подпись, Windows installer, CI, обновление с проверкой подлинности, сохранение исходной БД и неприменённых событий. Приёмка на Windows 11 и физическом POCO. |

Согласованные требования и границы трёх этапов описаны в [UX_REFINEMENT.md](UX_REFINEMENT.md). Правила Perfect week и XP при отключённых отчётах нужно согласовать до реализации Progression.



