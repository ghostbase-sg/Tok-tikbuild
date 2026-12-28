# JerkTok 1.0.0 · Build 5

iOS 15+ · arm64 · TikTok 48.3.0 (483034) · RU / EN

## Начало работы

Откройте **Профиль → ☰ → Настройки и конфиденциальность → JerkTok**. На новой установке функции выключены. Настройки Build 4 читаются автоматически. Используйте поиск на главном экране или закрепите до пяти переключателей кнопкой с булавкой.

- **Загрузки → Включить быструю загрузку** добавляет на публикацию стрелку. Нажмите её для сохранения разрешённой копии без водяного знака. Удерживайте для других вариантов. Если загрузки уже включены, выберите «Только без водяного знака» и «Сохранять одним нажатием». При отсутствии такой копии строгий режим ничего не подменяет.
- **Загрузки → Резервная загрузка видео** предлагает [DrummerDuck](https://download-tktk-video.drummerduck.com/developers), когда у разрешённого публичного ролика нет готовой чистой копии или её адреса не работают. По умолчанию нужно согласие на каждый запрос. Сервис видит публичный адрес ролика без параметров и ваш IP. Вариант «Только TikTok» отключает резерв. Выбор сохраняется на устройстве отдельно от файла настроек. Сервис ограничивает частоту запросов и не гарантирует результат.
- **Оформление** позволяет скрыть «Профиль». Чтобы снова открыть JerkTok, коснитесь нижней панели двумя пальцами.
- **Ghost Mode** использует видимые переключатели TikTok. Выберите пункты и откройте указанные разделы. Статус показывает последнюю проверку интерфейса. Выход из режима сохраняет выбор и оставляет настройки аккаунта как есть. Отдельных переключателей для историй, репостов, ленты друзей, набора текста и персональных исключений в этом режиме нет.
- **Сообщения** позволяют хранить локально текст, уже показанный обычными сообщениями. Исчезающие сообщения исключены. Face ID защищает выбранный диалог внутри приложения. Уведомления iOS настраиваются отдельно.
- **Язык и данные** содержит выбор языка, импорт, экспорт и сброс. История и блокировки чатов не переносятся через файл настроек.

## Getting started

Open **Profile → ☰ → Settings and privacy → JerkTok**. Features start off on a fresh install. Build 4 preferences carry over. Search in either language or use the pin button to keep up to five switches on the main screen.

- **Downloads → Enable one-tap save** adds an arrow to posts. Tap it to save a permitted watermark-free copy. Touch and hold for more options. If downloads are already enabled, choose “No watermark only” and “One-tap save”. The strict option never substitutes a standard copy.
- **Downloads → Video download fallback** offers [DrummerDuck](https://download-tktk-video.drummerduck.com/developers) when a permitted public video lacks a usable watermark-free file. By default the app asks before each request. The service sees the public video URL with its query removed and your IP address. Choose “TikTok only” to disable this fallback. Your choice is local and excluded from settings files. The service has rate limits and cannot guarantee a result.
- If you hide Profile under **Appearance**, a two-finger tap on the tab bar opens JerkTok.
- **Ghost Mode** works with visible TikTok switches. Select which ones to turn off and open the listed pages. Status reflects the last observed switch state. Turning off Ghost Mode keeps your choices and leaves the account settings as they are. This mode does not cover Stories, reposts, Friends feed views, typing or per-person exceptions.
- **Direct messages** can keep a local copy of previously displayed ordinary text messages. Disappearing messages are excluded. Face ID protects the selected chat inside the app. Manage iOS notifications separately.
- **Language and data** includes language selection, import, export and reset. Settings files exclude local history and chat locks.

## Arch Linux

The compiler and SDK are local inputs. Use a Linux Swift distribution, a compatible Xcode Developer directory, a directory containing the Darwin linker and SwiftUI macro server, and the Linux support libraries for those tools. Bootstrap copies the inputs once. All subsequent commands run offline in the independent `build/arch-ios` directory.

```bash
bash Scripts/bootstrap-linux.sh "$LINUX_SWIFT" "$DEVELOPER_DIR" "$DARWIN_BIN" "$SUPPORT_LIBS" build/arch-ios
bash Scripts/linux.sh test
bash Scripts/linux.sh check
bash Scripts/linux.sh build
bash Scripts/linux.sh release
```

`build` updates changed objects and their dependencies in `build/arch-ios/work/main/build/out`. Use `JT_JOBS` for compiler parallelism and `JT_WORK` for an independent worker. `release` builds an optimized unsigned dylib and framework in `dist/Build5`.

Local packaging requires the verified unsigned JerkTok Build 4 already present in `dist/Build4` or supplied as the last argument. Only the JerkTok framework executable and its Info.plist are replaced.

```bash
bash Scripts/linux.sh quick-ipa
bash Scripts/linux.sh ipa
bash Scripts/linux.sh verify
```

`quick-ipa` packages the incremental build inside the worker. `ipa` packages the optimized release in `dist/Build5`. With the base available, `verify` compares every other member against Build 4. Signing is separate.

## macOS and verification

The fallback is `bash Scripts/build.sh` with Xcode 26 or the manual GitHub Actions workflow. The `preview_only` option runs the settings and media checks in iOS Simulator without building a device library. Simulator screenshots show the JerkTok interface in isolation. TikTok integration and device-specific behavior require an iPhone.

Only original sources and build scripts are tracked. Keep application archives, SDKs, signing material, extracted resources and local builds out of Git.
