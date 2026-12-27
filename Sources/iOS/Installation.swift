import SwiftUI
import UniformTypeIdentifiers
import Security

// Only a user-initiated test. The query always includes a new random account and
// our own service name. No enumeration, explicit access group, sync or login data.
enum LocalKeychain {
    enum Phase: String { case add, read, delete, verify }
    enum Result {
        case success(SigningAssessment.Access)
        case failure(OSStatus,Phase)

        var summary: String {
            switch self {
            case let .failure(code,phase):
                let action: String
                switch phase {
                case .add: action = tr("Не удалось создать запись","Could not add the test item")
                case .read: action = tr("Ошибка чтения","Could not read the test item")
                case .delete: action = tr("Не удалось удалить тестовую запись","Could not remove the test item")
                case .verify: action = tr("Данные или класс защиты не совпали","Test data or protection class mismatch")
                }
                let detail: String
                switch code {
                case errSecInteractionNotAllowed:
                    detail = tr("Разблокируйте устройство и повторите проверку.","Unlock the device and try again.")
                case errSecMissingEntitlement:
                    detail = tr("Проверьте права связки ключей в подписи.","Check the Keychain entitlements in the signature.")
                default: detail = ""
                }
                return action + " (\(code)). " + detail
            case let .success(access):
                let message = tr("Запись, чтение и удаление в группе по умолчанию работают.",
                                 "Write, read and delete succeeded in the default group.")
                if access.matchesDeclaredDefault == false {
                    return message + tr(" Фактическая группа отличается от заявленной.",
                                        " The observed group differs from the declared default.")
                }
                return message
            }
        }
    }

    static func check(using audit: InstallationAudit = .read()) -> Result {
        let marker = Data(UUID().uuidString.utf8)
        let identity: [String:Any] = [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"sg.ghostbase.JerkTok.installation-check",
            kSecAttrAccount as String:UUID().uuidString,
            kSecAttrSynchronizable as String:false
        ]
        var add = identity
        add[kSecValueData as String] = marker
        // Use the device-only protection class used by GTMAppAuth 4.1.1.
        // Our random service/account tuple is isolated from every SDK item.
        let protection = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecAttrAccessible as String] = protection
        let added = SecItemAdd(add as CFDictionary,nil)
        guard added == errSecSuccess else { return .failure(added,.add) }

        var query = identity
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var output: CFTypeRef?
        let read = SecItemCopyMatching(query as CFDictionary,&output)
        let removed = SecItemDelete(identity as CFDictionary)
        guard removed == errSecSuccess else { return .failure(removed,.delete) }
        guard read == errSecSuccess else { return .failure(read,.read) }
        guard let item = output as? [String:Any], item[kSecValueData as String] as? Data == marker,
              item[kSecAttrAccessible as String] as? String == (protection as String)
        else { return .failure(errSecDecode,.verify) }
        return .success(audit.signing.compare(item[kSecAttrAccessGroup as String] as? String))
    }
}

struct DiagnosticText: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    let bytes: Data
    init(_ snapshot: LoginJournal.Snapshot) { bytes = Data(snapshot.text.utf8) }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:bytes)
    }
}

struct Installation: View {
    var quick = false
    var canReturn = false
    var canSkipSaving = false
    @ObservedObject private var model = Model.shared
    @ObservedObject private var journal = LoginJournal.shared
    @ObservedObject private var profile = GoogleProfile.shared
    @State private var checking = false
    @State private var audit: InstallationAudit?
    @State private var result: LocalKeychain.Result?
    @State private var exporting = false
    @State private var document: DiagnosticText?
    @State private var confirm = false
    @State private var error: String?
    private let actual = Bundle.main.bundleIdentifier
    private let requested = Bundle.main.infoDictionary?["JerkTokInstallID"] as? String

    private var recording: Bool { journal.snapshot.recording }
    private var hasLog: Bool { !journal.snapshot.entries.isEmpty }
    private var recordTitle: String {
        if recording { return tr("Остановить запись","Stop recording") }
        return hasLog ? tr("Записать заново","Replace recording") : tr("Начать запись","Start recording")
    }
    private func start() {
        journal.begin()
        if quick { LoginAccess.shared.close() }
    }
    private func export() {
        journal.snapshotForExport { copy in
            document = DiagnosticText(copy)
            exporting = true
        }
    }
    @ViewBuilder private var journalSection: some View {
        Section {
            if let last = journal.snapshot.entries.last {
                HStack {
                    Circle().fill(recording ? Color.red : Color.secondary).frame(width:8,height:8)
                    Text(recording ? tr("Идёт запись","Recording") : tr("Журнал готов","Log available"))
                    Spacer()
                    Text("+\(last.seconds) " + tr("с","s")).monospacedDigit().foregroundColor(.secondary)
                }
                if journal.snapshot.entries.contains(where:{ $0.code == .recoveredAfterRelaunch }) {
                    Text(tr("Сохранились события до прерывания предыдущего запуска.",
                            "Events from the interrupted run are available.")).font(.footnote)
                }
            }
            Button {
                if recording { journal.stop() }
                else if hasLog { confirm = true }
                else { start() }
            } label: { Label(recordTitle,systemImage:recording ? "stop.circle":"record.circle") }
            if hasLog {
                Button(action:export) {
                    Label(tr("Сохранить журнал в Файлы","Save log to Files"),systemImage:"square.and.arrow.up")
                }
                if !recording {
                    Button(tr("Удалить журнал","Delete log"),role:.destructive) { journal.erase() }
                }
            }
            if journal.snapshot.diskError {
                Text(tr("Хранилище недоступно. Экспортируйте журнал до закрытия приложения.",
                        "Storage unavailable. Export before closing the app.")).foregroundColor(.orange).font(.footnote)
            }
        } header: {
            Text(tr("Диагностика входа","Sign-in diagnostics"))
        } footer: {
            Text(tr("Запустите запись и повторите вход. Чтобы открыть этот экран во время загрузки, удерживайте два пальца 1,5 секунды. Если приложение не отвечает, откройте его заново и повторите жест.",
                    "Start recording and try signing in. Hold two fingers for 1.5 seconds to open this screen while loading. If the app stops responding, relaunch it and repeat the gesture."))
        }
        .confirmationDialog(tr("Заменить предыдущую запись?","Replace the previous recording?"),
                            isPresented:$confirm,titleVisibility:.visible) {
            Button(tr("Начать заново","Start over"),role:.destructive) { start() }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        }
    }

    private func checkRow(_ title: String,_ value: Bool?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.map { $0 ? tr("Да","Yes"):tr("Нет","No") } ?? "—")
                .foregroundColor(.secondary)
        }
    }
    @ViewBuilder private var config: some View {
        Section {
            if let a = audit {
                HStack {
                    Text(tr("Входящие схемы","Incoming schemes")); Spacer()
                    Text("\(a.count)").monospacedDigit().foregroundColor(.secondary)
                }
                checkRow(tr("Схема Google","Google callback"),a.google)
                checkRow(tr("Схема Facebook","Facebook callback"),a.facebook)
                checkRow(tr("ID совпадает с настройкой Google","ID matches Google configuration"),a.googleBundle)
                checkRow(tr("Вход с Apple указан в подписи","Apple sign-in declared"),a.apple)
                checkRow(tr("App ID в подписи соответствует Bundle ID","Signed App ID matches bundle ID"),a.signingID)
                if a.signing.identity == .different {
                    Text(tr("В декларации подписи указан другой Bundle ID. Проверьте App ID и профиль этой установки.",
                            "The signature declares a different bundle ID. Check this installation’s App ID and profile."))
                        .font(.footnote).foregroundColor(.orange)
                } else if a.signing.identity == .wildcard || a.signing.identity == .malformed {
                    Text(tr("В подписи нет конкретного App ID для сравнения.",
                            "The declaration does not specify a comparable App ID.")).font(.footnote)
                }
                checkRow(tr("Профиль допускает Bundle ID","Profile covers bundle ID"),a.signing.profileAllowsBundle)
                checkRow(tr("Префикс подписи как в профиле","Signing prefix matches profile"),a.signing.profileMatchesPrefix)
                checkRow(tr("App ID соответствует профилю","Declared App ID fits profile"),a.signing.profileAllowsDeclaration)
                checkRow(tr("Префикс как в Info.plist","Prefix matches Info.plist"),a.prefix)
                checkRow(tr("Первая группа Keychain равна App ID","Default Keychain group equals App ID"),a.primaryGroup)
                checkRow(tr("Общий контейнер указан в подписи","Shared container declared"),a.sharedContainer)
            } else { ProgressView() }
        } header: {
            Text(tr("Конфигурация","Configuration"))
        } footer: {
            Text(tr("Прочерк означает, что сравнение недоступно. У другой команды префикс может отличаться. Общая группа Keychain допустима. Регистрация схем и наличие разрешения в подписи не гарантируют вход. Если обе копии принимают одну ссылку, iOS может открыть другую копию.",
                    "A dash means unavailable. A new signer may use a different prefix. A shared default Keychain group is valid. Registered callbacks and declared capabilities cannot confirm sign-in. If both copies handle the same link, iOS may open the other app."))
        }
        Section {
            VStack(alignment:.leading,spacing:6) {
                Text("Bundle ID").font(.footnote).foregroundColor(.secondary)
                Text(actual ?? "—").font(.body.monospaced()).textSelection(.enabled)
            }
            if let requested, actual != requested {
                VStack(alignment:.leading,spacing:6) {
                    Text(tr("При подписании ID изменён. В пакете был указан","The signer changed the ID. The package specified"))
                    Text(requested).font(.footnote.monospaced()).textSelection(.enabled)
                }
            }
        } footer: {
            Text(tr("Для обновлений сохраняйте тот же Bundle ID и команду разработчика.",
                    "Keep the same bundle ID and development team for updates."))
        }
    }
    var body: some View {
        Form {
            if let step = profile.step {
                Section {
                    VStack(alignment:.leading,spacing:4) {
                        Text(step.title).font(.headline)
                        Text(step.detail).font(.subheadline).foregroundColor(.secondary)
                    }
                }
            }
            if quick && canSkipSaving {
                Section {
                    Button(tr("Снять галочку сохранения входа","Uncheck save login info")) {
                        if !LoginAccess.shared.skipSaving() {
                            error = tr("Проверьте галочку на экране TikTok.","Check the option on the TikTok screen.")
                        }
                    }
                } footer: {
                    Text(tr("Изменится только галочка на открытой форме TikTok. Вход подтвердите на этой же форме. Сохранённые пароли и настройки iCloud останутся без изменений.",
                            "Only the checkbox on the current TikTok form will change. Finish signing in on that form. Saved passwords and iCloud settings are untouched."))
                }
            }
            if quick && canReturn {
                Section {
                    Button(tr("Вернуться к выбору способа входа","Back to sign-in methods")) {
                        if !LoginAccess.shared.returnToChoice() {
                            error = tr("Экран изменился. Откройте меню заново.","The screen changed. Open this menu again.")
                        }
                    }
                } footer: {
                    Text(tr("Будет закрыт текущий шаг входа. Несохранённый ввод может пропасть.",
                            "This closes the current sign-in step. Unsaved input may be lost."))
                }
            }
            if quick && !recording {
                Section {
                    Button { LoginAccess.shared.watchHere() } label: {
                        Label(tr("Следить за ожиданием без записи","Watch for delays without logging"),systemImage:"timer")
                    }
                } footer: {
                    Text(tr("Если индикатор виден 20 секунд, появится меню. Наблюдение длится 3 минуты. Запись журнала тоже включает эту проверку.",
                            "A menu appears after 20 seconds of continuous loading. Monitoring lasts 3 minutes and is also active while recording."))
                }
            }
            Section {
                Toggle(Flag.monitorLogin.title,isOn:model.toggle(.monitorLogin))
            } footer: {
                Text(tr("По умолчанию JerkTok проверяет задержки только по запросу. Автопроверка следит за индикатором на экране входа и за загрузкой профиля Google. Журнал включается отдельно.",
                        "By default, JerkTok checks for delays only on request. Automatic checks watch the sign-in indicator and Google profile loading. Recording starts separately."))
            }
            journalSection
            Section {
                Button {
                    checking = true
                    DispatchQueue.global(qos:.userInitiated).async {
                        let outcome = LocalKeychain.check()
                        DispatchQueue.main.async { result = outcome; checking = false }
                    }
                } label: {
                    HStack {
                        Text(tr("Проверить связку ключей","Check Keychain"))
                        if checking { Spacer(); ProgressView() }
                    }
                }.disabled(checking)
                if let result { Text(result.summary).font(.subheadline) }
            } footer: {
                Text(tr("При проверке и записи JerkTok создаёт и удаляет свою случайную запись. Журнал содержит только коды состояний, ошибок и время от старта. Без ввода, ссылок, идентификаторов и токенов. Запись длится до 3 минут.",
                        "Checks and recordings create and remove one random test item. Only state and error codes and elapsed time are logged for up to 3 minutes. No input, URLs, identifiers or tokens."))
            }
            config
        }
        .navigationTitle(tr("Установка и вход","Installation and sign-in"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.cancellationAction) {
                if quick {
                    Button(tr("Закрыть","Close")) { LoginAccess.shared.close() }
                }
            }
        }
        .onAppear {
            journal.restore()
            DispatchQueue.global(qos:.utility).async {
                let current = InstallationAudit.read()
                DispatchQueue.main.async { audit = current }
            }
        }
        .fileExporter(isPresented:$exporting,document:document,contentType:.plainText,
                      defaultFilename:"JerkTok-\(journal.snapshot.build)-login") { outcome in
            if case .failure = outcome { error = tr("Не удалось сохранить файл.","Could not save the file.") }
        }
        .alert(tr("Установка и вход","Installation and sign-in"),isPresented:Binding(
            get:{ error != nil },set:{ if !$0 { error = nil } })) {
                Button("OK") {}
        } message: { Text(error ?? "") }
    }
}
