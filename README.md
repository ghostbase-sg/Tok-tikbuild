# JerkTok 1.0.0 · Build 5.1

iOS 15+ · arm64 · TikTok 48.3.0 (483034) · RU / EN

## Начало работы

В этой сборке рядом с заголовком JerkTok отображается **5.1**, справа вверху есть булавка. В разделе «Основное» сразу под Ghost Mode находятся «Загрузки». Версия самого TikTok остаётся 48.3.0 (483034). Старые пакеты с надписью «Сборка 5» могут содержать другой интерфейс.

Откройте **Профиль → ☰ → Настройки и конфиденциальность → JerkTok**. Сохранение видео доступно сразу. Настройки Build 4 переносятся автоматически. Используйте поиск на главном экране или закрепите до пяти переключателей кнопкой с булавкой.

- **Сохранить видео** можно одним нажатием на стрелку в ленте, когда доступна разрешённая копия без водяного знака. Удерживайте стрелку для разового выбора качества. В разделе «Загрузки» настройте качество по умолчанию, место сохранения и положение кнопки.
- **Исходный размер** выбирает лучшее доступное разрешение и битрейт без перекодирования. JerkTok получает файл напрямую с серверов TikTok и проверяет его до сохранения. Ссылки не передаются сторонним загрузчикам. Надписи, добавленные при монтаже, остаются в кадре.
- **Действия с публикацией** открываются удержанием стрелки или касанием видео двумя пальцами. В меню доступны включённые инструменты. В режиме «Чистый экран» коснитесь значка глаза, чтобы вернуть интерфейс.
- **Комментарии → Прозрачность фона** меняет только подложку. 0% сохраняет штатный вид, 100% убирает фон. Текст, фото, стикеры и кнопки сохраняют свою видимость. Чтобы видео не уменьшалось при открытии комментариев, включите отдельный параметр в том же разделе.
- **Оформление** позволяет скрыть «Профиль». Чтобы снова открыть JerkTok, коснитесь нижней панели двумя пальцами.
- **Ghost Mode** использует видимые переключатели TikTok. Выберите пункты и откройте указанные разделы. Статус показывает последнюю проверку интерфейса. Выход из режима сохраняет выбор и оставляет настройки аккаунта как есть. Отдельных переключателей для историй, репостов, ленты друзей, набора текста и персональных исключений в этом режиме нет.
- **Сообщения** позволяют хранить локально текст, уже показанный обычными сообщениями. Исчезающие сообщения исключены. Face ID защищает выбранный диалог внутри приложения. Уведомления iOS настраиваются отдельно.
- **Язык и данные** содержит выбор языка, импорт, экспорт и сброс. История и блокировки чатов не переносятся через файл настроек.

## Getting started

Look for **5.1** next to JerkTok in the title bar and a pin in the upper right. Downloads is directly below Ghost Mode in General. The host version stays at 48.3.0 (483034). Older packages labeled Build 5 may show a different interface.

Open **Profile → ☰ → Settings and privacy → JerkTok**. Saving videos is built in. Build 4 preferences carry over. Search in either language or use the pin button to keep up to five switches on the main screen.

- **Save video** with one tap on the arrow in the feed when a permitted watermark-free copy is available. Touch and hold the arrow to pick the quality for a single download. Set your default quality, destination and button position under Downloads.
- **Original size** prefers the highest available resolution and bitrate without re-encoding. JerkTok downloads directly from TikTok and checks the file before saving. Links are never sent to third-party downloaders. Marks added during editing stay in the picture.
- **Post actions** open with a long press on the arrow or a two-finger tap on the video. Enabled tools appear in this sheet. Tap the eye to leave Clear display.
- **Comments → Background transparency** changes the backing only. At 0% TikTok keeps its usual background. At 100% the background is clear. Text, photos, stickers and buttons keep their own opacity. Keeping the video at its original size is a separate setting on the same page.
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

`build` updates changed objects and their dependencies in `build/arch-ios/work/main/build/out`. Use `JT_JOBS` for compiler parallelism and `JT_WORK` for an independent worker. `release` writes the standalone optimized library, framework and ZIP to `dist/Build5.1-library`. This keeps the last complete IPA and its matching binaries together.

Local packaging requires the verified unsigned JerkTok Build 4 already present in `dist/Build4` or supplied as the last argument. Only the JerkTok framework executable and its Info.plist are replaced.

```bash
bash Scripts/linux.sh quick-ipa
bash Scripts/linux.sh ipa
bash Scripts/linux.sh verify
```

`quick-ipa` packages the incremental build inside the worker. `ipa` produces the complete optimized set (IPA, dylib, framework and ZIP) in `dist/Build5.1`. Its version is checked against the in-app label and the embedded framework. With the base available, `verify` compares every other member against Build 4. Signing is separate.

## macOS and verification

The fallback is `bash Scripts/build.sh` with Xcode 26 or the manual GitHub Actions workflow. By default the workflow is manual with `preview_only` selected. It runs the settings and media checks in iOS Simulator without building a device library. Simulator screenshots show the JerkTok interface in isolation. TikTok integration and device-specific behavior require an iPhone.

Only original sources and build scripts are tracked. Keep application archives, SDKs, signing material, extracted resources and local builds out of Git.
