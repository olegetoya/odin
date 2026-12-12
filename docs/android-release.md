# ODIN Android Production Release

APK для распространения собирается из flavor `production` и точки входа `lib/main.dart`. Для установки поверх предыдущего выпуска сохраняйте `applicationId` `app.odin.odin`, подписывайте APK тем же ключом и увеличивайте `versionCode` с каждым выпуском.

## Первичная настройка подписи

Создайте постоянный ключ один раз до первого распространения APK. На следующих компьютерах восстановите тот же keystore из резервной копии. Следующие команды создают ключ в PowerShell на компьютере с JDK.

```powershell
$keyDir = Join-Path $env:LOCALAPPDATA 'ODIN/Signing'
New-Item -ItemType Directory -Force -Path $keyDir | Out-Null
$keyFile = Join-Path $keyDir 'odin-production.jks'
if (Test-Path -LiteralPath $keyFile) { throw 'Restore or reuse the existing ODIN production key.' }
keytool -genkeypair -v -storetype JKS -keystore $keyFile -alias odin-production -keyalg RSA -keysize 4096 -validity 36500
```

Введите стойкий пароль по запросу `keytool` и сохраните его в менеджере паролей. Для JKS можно задать отдельный пароль ключа или подтвердить пароль хранилища клавишей Enter. Храните keystore вне репозитория в каталоге с доступом только для владельца ключа. Определить формат и прочитать отпечаток сертификата можно командой `keytool -list -v -storetype JKS -keystore $keyFile -alias odin-production`.

Создайте локальный файл `android/key.properties` в UTF-8 без BOM. Подставьте фактические значения и используйте прямые слеши в пути Windows. Относительные пути вычисляются от каталога `android/`. Файл читается как Java Properties. Каждый обратный слеш в значении пароля записывайте как `\\`, а начальные пробелы экранируйте обратным слешем.

```properties
storeFile=C:/Users/USERNAME/AppData/Local/ODIN/Signing/odin-production.jks
storePassword=STORE_PASSWORD
keyAlias=odin-production
keyPassword=KEY_PASSWORD
```

Ограничьте доступ к файлу своей учётной записью. Keystore и `key.properties` исключены из Git. Храните пароли в менеджере паролей и локальном `key.properties`. Production Release требует все четыре параметра и доступный keystore. Development и Production Debug используют отладочную подпись.

## Выпуск следующего APK

1. В `pubspec.yaml` установите `version: X.Y.Z+N`, где `N` больше максимального `versionCode` среди распространённых Production Release APK. Для сверки прочитайте `versionCode` последнего опубликованного APK с помощью `aapt2 dump badging <путь-к-APK>`. Храните номер в `pubspec.yaml` и архиве выпусков. Например, после `0.1.0+1` можно выпустить `0.1.1+2`.
2. Соберите один APK для поддерживаемых ABI из корня проекта.

   ```powershell
   flutter build apk --release --flavor production -t lib/main.dart
   ```

3. Проверьте APK `build/app/outputs/flutter-apk/app-production-release.apk` с помощью Android SDK Build Tools. Подставьте установленную версию Build Tools и при необходимости свой путь к SDK.

   ```powershell
   $tools = "$env:LOCALAPPDATA/Android/Sdk/build-tools/36.0.0"
   $apk = 'build/app/outputs/flutter-apk/app-production-release.apk'
   & "$tools/apksigner.bat" verify --verbose --print-certs $apk
   & "$tools/aapt2.exe" dump badging $apk | Select-String "^package:"
   ```

   Сверьте SHA-256 сертификата с сохранённым отпечатком и предыдущим релизом, имя пакета с `app.odin.odin` и номер с `N`. Архивируйте APK каждого выпуска с версией и отпечатком сертификата.
4. На отдельном тестовом эмуляторе или устройстве установите предыдущий релиз и создайте тестовую задачу, отметку трекера, цель и измените настройку. Остановите приложение, установите новый APK поверх старого командой `adb -s <test-device-id> install -r <новый-APK>`, откройте ODIN и проверьте те же данные. Для первого релиза используйте две тестовые сборки с возрастающим `--build-number` и одной подписью. Тестовые APK храните отдельно от выпусков.

## Уже установленный Production Debug

Production Debug использует тот же `app.odin.odin` и подписан отладочным сертификатом. При попытке установить APK с новым сертификатом Android отклоняет обновление с `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. Существующая установка и её данные остаются на устройстве. Повышение `versionCode` не устраняет несовпадение сертификатов. [Правила обновления Android](https://developer.android.com/google/play/app-updates#how-android-handles-app-updates).

Если на устройстве есть нужные данные, сохраните установленное приложение и оригинальный debug keystore. Для тестирования Release используйте отдельное устройство или чистый эмулятор. Переход существующего Production Debug на новый ключ требует отдельного проверенного способа переноса данных. Удаление приложения и очистка хранилища стирают локальные данные.

## Резервное копирование ключа

Сохраните две зашифрованные копии `odin-production.jks` в разных местах, одно из которых доступно офлайн. Пароли храните отдельно в менеджере паролей с настроенным восстановлением доступа. Запишите alias, тип хранилища и SHA-256 сертификата рядом с архивом выпусков. Проверьте восстановление из копии через `keytool -list -v` и подпись тестового APK. При утрате ключа пользователи уже распространённых APK не смогут установить обычное обновление поверх своей версии.

## Проверка обновления на Android 13

На эмуляторе x86-64 сборки Production Release с `versionCode` 2 и 3 имели одинаковый SHA-256 сертификата временного тестового ключа. После `adb install -r` и холодного запуска через интерфейс ODIN проверены данные SQLite. Сохранились завершённая задача, отметка трекера, связанная цель с прогрессом 1 из 3 и включённая настройка Daily Review.

На отдельном эмуляторе попытка обновить Production Debug с `versionCode` 1 этим Release APK завершилась `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. Версия установленного APK и SHA-256 его тестовой базы SQLite совпали до и после попытки. `PRAGMA integrity_check` вернул `ok`. Для распространения создайте постоянный ключ по инструкции выше и повторите проверку подписи APK.
