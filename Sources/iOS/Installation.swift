import SwiftUI
import Security

// Only a user-initiated test. The query always includes a new random account and
// our own service name. No enumeration, explicit access group, sync or login data.
enum LocalKeychain {
    enum Result {
        case success(privateGroup: Bool?, prefixChanged: Bool)
        case failure(OSStatus)

        var summary: String {
            switch self {
            case let .failure(code):
                return tr("Ошибка связки ключей","Keychain error") + " (\(code))"
            case .success(_,true):
                return tr("Запись и чтение работают. Префикс в Info.plist отличается от префикса группы приложения.",
                          "Read and write succeeded. The prefix in Info.plist differs from the app group prefix.")
            case .success(true,false):
                return tr("Запись, чтение и удаление в группе этой установки работают.",
                          "Write, read and delete succeeded in this installation’s group.")
            case .success(false,false):
                return tr("Проверка пройдена. Группа по умолчанию отличается от App ID этой установки.",
                          "Test passed. The default group differs from this installation’s App ID.")
            case .success(nil,false):
                return tr("Запись, чтение и удаление работают. Системная группа не указана.",
                          "Write, read and delete succeeded. The system did not report the group.")
            }
        }
    }

    static func check() -> Result {
        let marker = Data(UUID().uuidString.utf8)
        let identity: [String:Any] = [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"sg.ghostbase.JerkTok.installation-check",
            kSecAttrAccount as String:UUID().uuidString,
            kSecAttrSynchronizable as String:false
        ]
        var add = identity
        add[kSecValueData as String] = marker
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added = SecItemAdd(add as CFDictionary,nil)
        guard added == errSecSuccess else { return .failure(added) }

        var query = identity
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var output: CFTypeRef?
        let read = SecItemCopyMatching(query as CFDictionary,&output)
        let removed = SecItemDelete(identity as CFDictionary)
        guard removed == errSecSuccess else { return .failure(removed) }
        guard read == errSecSuccess else { return .failure(read) }
        guard let item = output as? [String:Any], item[kSecValueData as String] as? Data == marker
        else { return .failure(errSecDecode) }
        guard let group = item[kSecAttrAccessGroup as String] as? String,
              let id = Bundle.main.bundleIdentifier, let dot = group.firstIndex(of:".")
        else { return .success(privateGroup:nil,prefixChanged:false) }
        let prefix = String(group[...dot])
        let own = group == prefix + id
        let advertised = Bundle.main.infoDictionary?["AppIdentifierPrefix"] as? String
        return .success(privateGroup:own,prefixChanged:own && advertised != nil && advertised != prefix)
    }
}

struct Installation: View {
    @State private var checking = false
    @State private var result: LocalKeychain.Result?
    private let actual = Bundle.main.bundleIdentifier
    private let requested = Bundle.main.infoDictionary?["JerkTokInstallID"] as? String
    private var schemes: Int {
        let types = Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String:Any]]
        return (types ?? []).reduce(0) { $0 + (($1["CFBundleURLSchemes"] as? [String])?.count ?? 0) }
    }
    var body: some View {
        Form {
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
                Text(tr("JerkTok создаёт и удаляет случайную тестовую запись. Проверка не затрагивает пароли или сеансы TikTok и не подтверждает вход.",
                        "JerkTok creates and removes a random test item. This leaves TikTok passwords and sessions untouched and cannot verify sign-in."))
            }
            Section {
                Label(tr("Вход в отдельную копию","Signing in to a separate copy"),systemImage:"person.crop.circle")
                Text(tr("Для первого входа выберите почту или телефон в самом приложении. Если TikTok предлагает код, введите его там же.",
                        "For the first sign-in, choose email or phone in the app. If TikTok offers a code, enter it there."))
                Text(schemes == 0
                    ? tr("Входящие URL-схемы отключены. После входа через другое приложение возврат в эту копию может не работать.",
                         "Incoming URL schemes are turned off. Sign-in through another app may not return to this copy.")
                    : tr("Если обе копии принимают одну URL-схему, iOS может открыть другую копию.",
                         "If both copies register the same URL scheme, iOS may open the other copy."))
            }.font(.subheadline)
        }.navigationTitle(tr("Установка и вход","Installation and sign-in"))
    }
}
