# JerkTok 1.0.0 · Build 5.2

iOS 15+ · arm64 · TikTok 48.3.0 (483034) · RU / EN

## Начало работы

Откройте **Профиль → ☰ → Настройки и конфиденциальность → JerkTok**. Рядом с заголовком должна стоять версия **5.2**. Найти настройку можно на русском и английском. Булавка закрепляет до пяти переключателей на главном экране.

Для установки используется исходный Bundle ID TikTok `com.zhiliaoapp.musically`. Эта сборка занимает тот же идентификатор, что и версия из App Store. Для обновления важны идентификатор и подпись фактически установленного приложения.

- **Поделиться → Сохранить видео** и **удержание ролика → Сохранить видео** используют общий выбор файла на распознанных видео в ленте. Если доступна разрешённая версия без водяного знака, отдельный переключатель не нужен. Если такой версии нет, JerkTok предупредит об этом. Обычная копия TikTok может содержать водяной знак.
- **Загрузки** позволяют выбрать качество, место сохранения и положение стрелки. Нажмите стрелку на ролике, чтобы сохранить его, или удерживайте для разового выбора качества.
- **Исходный размер** выбирает лучшее доступное разрешение и битрейт без перекодирования. JerkTok получает файл напрямую с серверов TikTok и проверяет его до сохранения. Ссылки не передаются сторонним загрузчикам. Надписи, добавленные при монтаже, остаются в кадре.
- **Действия с публикацией** открываются удержанием стрелки или касанием видео двумя пальцами. В меню доступны включённые инструменты. В режиме «Чистый экран» коснитесь значка глаза, чтобы вернуть интерфейс.
- **Комментарии → Прозрачность фона** меняет только подложку. 0% сохраняет штатный вид, 100% убирает фон. Текст, фото, стикеры и кнопки сохраняют свою видимость. Чтобы видео не уменьшалось при открытии комментариев, включите отдельный параметр в том же разделе.
- **Кнопки и счётчики → Все счётчики** позволяет скрыть или вернуть цифры, оставив сами кнопки на месте. Каждую пару можно настроить отдельно.
- **Верхняя панель** управляет видимостью разделов ленты. **Нижняя панель** отвечает за расположение вкладок, подписи и Liquid Glass. Если скрыли «Профиль», коснитесь нижней панели двумя пальцами для входа в настройки.
- **Ghost Mode** использует видимые переключатели TikTok. Выберите пункты и откройте указанные разделы. Статус показывает последнюю проверку интерфейса. Выход из режима сохраняет выбор и оставляет настройки аккаунта как есть. Отдельных переключателей для историй, репостов, ленты друзей, набора текста и персональных исключений в этом режиме нет.
- **Сообщения → Антиудаление** сохраняет обычный текст локально. После включения учитываются и новые входящие до открытия чата, если TikTok передал текст и удалось подтвердить аккаунт и диалог. Исчезающие сообщения исключены. Если приложение выгружено или текст не доставлен до отзыва, сохранить его невозможно. Face ID защищает выбранный диалог внутри приложения.
- **Язык и данные** содержит выбор языка, импорт, экспорт и сброс. История и блокировки чатов не переносятся через файл настроек.

## Getting started

Open **Profile → ☰ → Settings and privacy → JerkTok** and look for **5.2** next to the title. Search in either language or use the pin button to keep up to five switches on the main screen.

This package uses the original TikTok bundle ID `com.zhiliaoapp.musically`. It shares its identifier with the App Store version. Update compatibility depends on the ID and signing identity of the installed app.

- **Share → Save video** and **long press → Save video** use the same file selection for recognized feed videos. When an authorized watermark-free copy is available, JerkTok selects it automatically. If unavailable, JerkTok displays a notice. A standard TikTok copy may have a watermark.
- **Downloads** controls default quality, destination and button position. Tap the arrow on a video to save it or hold it to choose the quality once.
- **Original size** prefers the highest available resolution and bitrate without re-encoding. JerkTok downloads directly from TikTok and checks the file before saving. Links are never sent to third-party downloaders. Marks added during editing stay in the picture.
- **Post actions** open with a long press on the arrow or a two-finger tap on the video. Enabled tools appear in this sheet. Tap the eye to leave Clear display.
- **Comments → Background transparency** changes the backing only. At 0% TikTok keeps its usual background. At 100% the background is clear. Text, photos, stickers and buttons keep their own opacity. Keeping the video at its original size is a separate setting on the same page.
- **Buttons and counts → All counts** hides or restores all four numbers independently of the buttons. Each pair can be adjusted separately.
- **Feed header** controls which feed tabs are visible. **Tab bar** controls tab layout, labels and Liquid Glass. If you hide Profile, a two-finger tap on the tab bar opens JerkTok.
- **Ghost Mode** works with visible TikTok switches. Select which ones to turn off and open the listed pages. Status reflects the last observed switch state. Turning off Ghost Mode keeps your choices and leaves the account settings as they are. This mode does not cover Stories, reposts, Friends feed views, typing or per-person exceptions.
- **Direct messages → Anti-Delete** saves ordinary text locally. After you enable it, new messages can be saved before you open a chat when TikTok delivers the text and the account and conversation are verified. Disappearing messages are excluded. If the app is terminated or the text was never delivered before recall, it cannot be saved. Face ID protects the selected chat inside the app.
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

`build` updates changed objects and their dependencies in `build/arch-ios/work/main/build/out`. Use `JT_JOBS` for compiler parallelism and `JT_WORK` for an independent worker. `release` writes the standalone optimized library, framework and ZIP to `dist/Build5.2-library`. This keeps the last complete IPA and its matching binaries together.

Local packaging requires the verified unsigned JerkTok Build 4 already present in `dist/Build4` or supplied as the last argument. Packaging replaces the JerkTok framework executable and its Info.plist, and restores the original installation IDs in the app and nine extension plists.

```bash
bash Scripts/linux.sh quick-ipa
bash Scripts/linux.sh ipa
bash Scripts/linux.sh verify
```

`quick-ipa` packages the incremental build inside the worker. `ipa` produces the complete optimized set (IPA, dylib, framework and ZIP) in `dist/Build5.2`. Its version is checked against the in-app label and the embedded framework. With the base available, `verify` checks the permitted plist changes and compares all remaining members against Build 4. Run `sha256sum -c Checksums.sha256` inside the release directory to check the IPA, library, framework, ZIP and source stamp together. Signing is separate.

## macOS and verification

The fallback is `bash Scripts/build.sh` with Xcode 26 or the manual GitHub Actions workflow. By default the workflow is manual with `preview_only` selected. It runs the settings and media checks in iOS Simulator without building a device library. Simulator screenshots show the JerkTok interface in isolation. TikTok integration and device-specific behavior require an iPhone.

Only original sources and build scripts are tracked. Keep application archives, SDKs, signing material, extracted resources and local builds out of Git.
