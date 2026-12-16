# ODIN

Локальное приложение для планирования и ежедневных отчётов на Windows и Android. Требования и исходные референсы находятся в `odin-spec/`. Реализованные этапы и результаты проверок указаны в [PROGRESS.md](PROGRESS.md), следующие этапы — в [ROADMAP.md](ROADMAP.md).

## Запуск

На Windows запустите двойным щелчком **scripts/Windows.cmd**. Для телефона включите USB-отладку, подтвердите подключение на устройстве и откройте **scripts/Android.cmd**. Скрипт также работает с одним запущенным Android-эмулятором.

```powershell
.\scripts\run-windows.ps1
.\scripts\run-android.ps1 -Device emulator-5554
.\scripts\run-windows.ps1 -Environment production
.\scripts\run-android.ps1 -Environment production
```

По умолчанию скрипты открывают development. Задачи, их история и оформление хранятся локально в SQLite. Development и production используют отдельные базы и разные Android application ID. Новый профиль начинает с пустого плана. Today использует локальную дату устройства. Minimum проверяет нижний порог, а Limit — верхний. Новые и существующие цели можно сохранять без даты окончания. Прежние поля XP сохраняются в SQLite для совместимости с существующими базами.

Для распространения APK используйте [инструкцию по подписи и выпуску Android Production Release](docs/android-release.md).

## Проверки

```powershell
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build windows --debug -t lib/main_dev.dart
flutter build apk --debug --flavor development -t lib/main_dev.dart
```

Для первой сборки нужны разрешение имён pub.dev, storage.googleapis.com, github.com и серверов Gradle/Maven, Android SDK с лицензиями и Visual Studio Build Tools с C++. Если Flutter сообщает о невозможности создавать символьные ссылки для плагинов, откройте `ms-settings:developers` и включите режим разработчика.

## Хранение

`lib/app` связывает окружение, тему и маршруты. В `lib/features` находятся экраны и репозитории задач и трекеров, в `lib/core` — работа с датами и SQLite. Drift открывает `odin_development.sqlite` или `odin_production.sqlite` в системном каталоге поддержки приложения. Схема v17 добавляет сохранение секундомера Duration и остатка времени к существующим данным. Для изменения схемы добавьте следующий шаг в список миграций и тест сохранения данных.

В проект не включаются локальные базы, ключи подписи и настройки SDK.




[Adaptive Layout & Settings](odin-spec/ODIN-Adaptive-Layout-and-Settings.md) описывает парные панели, Calendar Range, Scheduled Streak Freeze и структуру Settings. Результаты приёмки хранятся в [PROGRESS.md](PROGRESS.md).
