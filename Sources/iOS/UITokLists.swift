import SwiftUI
import UniformTypeIdentifiers

struct ListLink: View {
    @ObservedObject var model = Model.shared
    let group: Group
    let title: String?
    init(_ group: Group,title:String? = nil) { self.group = group; self.title = title }
    var body: some View {
        NavigationLink { EditList(group:group) } label: {
            SettingValue {
                Text(title ?? group.title).multilineTextAlignment(.leading)
            } value: {
                HStack(spacing:9) {
                    let count = model.config[group].count
                    Text(count == 0 ? (group == .blockedImages ? tr("Пусто","Empty"):tr("Добавить","Add")):String(count))
                        .font(.subheadline).foregroundColor(TokPalette.detail).monospacedDigit()
                    NextArrow()
                }
            }.foregroundColor(.primary).padding(.vertical,8).frame(minHeight:52).contentShape(Rectangle())
        }.buttonStyle(RowPress()).indexed(group.rawValue)
    }
}

extension Group {
    var isUser: Bool { [.authors,.exceptions,.alwaysShow,.mutedCommenters,.myHandle].contains(self) }
    var explanation: String {
        switch self {
        case .authors: return tr("Публикации этих авторов будут скрыты только на этом устройстве.",
                                 "Hide these creators’ posts on this device only.")
        case .alwaysShow: return tr("Эти авторы остаются в ленте даже при совпадении с фильтром.",
                                    "Keep posts by these creators even if they match a filter.")
        case .exceptions: return tr("Репосты этих людей остаются в ленте. Другие фильтры по-прежнему работают.",
                                    "Keep reposts by these people. Other filters still apply.")
        case .mutedCommenters: return tr("Комментарии этих пользователей будут скрыты только в JerkTok.",
                                         "Hide these users’ comments in JerkTok only.")
        case .tags: return tr("Совпадение по целому хештегу. «#море» не скроет «#морепродукты».",
                              "Matches the entire hashtag. #sea won’t hide #seafood.")
        case .blockedImages: return tr("Откройте меню комментария, чтобы добавить стикер или фото. Смахните запись влево, чтобы вернуть изображение.",
                                       "Use the comment menu to add a sticker or photo. Swipe left to unblock it.")
        case .words,.commentWords:
            return tr("Регистр не важен. Чтобы добавить несколько фраз, разделите их запятыми или строками.",
                      "Matches ignore case. Separate multiple phrases with commas or line breaks.")
        default: return tr("Смахните влево для удаления.","Swipe left to remove an entry.")
        }
    }
    var example: String {
        if isUser { return tr("@ник","@username") }
        if self == .tags { return tr("#путешествия","#travel") }
        return tr("Слово или фраза","Word or phrase")
    }
    func entry(_ input: String) -> String? {
        let v = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !v.isEmpty, v.count <= 160 else { return nil }
        if isUser {
            let handle = "@"+account(v)
            guard Recognition.isHandle(handle) else { return nil }
            return handle
        }
        if self == .tags {
            let tag = String(v.drop(while:{ $0 == "#" }))
            guard !tag.isEmpty, tag.count < 160,
                  tag.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
            return "#"+tag
        }
        return v
    }
    func normalized(_ raw:String) -> String { normal(entry(raw) ?? raw) }
}

struct EditList: View {
    @ObservedObject var model = Model.shared
    let group: Group
    @State private var entry = ""
    @State private var filter = ""
    @State private var clear = false
    @FocusState private var focused: Bool
    private var values: [String] { model.config[group] }
    private var filtered: [String] {
        let key = normal(filter)
        return key.isEmpty ? values:values.filter { normal($0).contains(key) }
    }
    private var additions: [String] {
        guard !entry.isEmpty, values.count < 500 else { return [] }
        var seen = Set(values.map { group.normalized($0) })
        let chunks = entry.prefix(32000).split { $0 == "," || $0.isNewline }
        let unique = chunks.compactMap { group.entry(String($0)) }.filter { seen.insert(normal($0)).inserted }
        return Array(unique.prefix(max(0,500-values.count)))
    }
    var body: some View {
        let rows = filtered
        let pending = additions.count
        List {
            if group != .blockedImages {
                Section {
                    HStack(spacing:10) {
                        TextField(group.example,text:$entry).focused($focused)
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                            .submitLabel(.done).onSubmit(add)
                        Button(action:add) {
                            if pending > 1 {
                                Text("+\(pending)").font(.system(size:17,weight:.bold)).monospacedDigit().frame(minWidth:44,minHeight:44)
                            } else {
                                Image(systemName:"plus.circle.fill").font(.system(size:22)).frame(width:44,height:44)
                            }
                        }.buttonStyle(.borderless).accessibilityLabel(tr("Добавить","Add")).disabled(pending == 0)
                    }
                } footer: {
                    VStack(alignment:.leading,spacing:4) {
                        if !normal(entry).isEmpty && pending == 0 {
                            Text(values.count >= 500 ? tr("Достигнут лимит в 500 записей","The 500-entry limit has been reached"):
                                tr("Проверьте формат или повтор в списке.","Check the format or look for a duplicate."))
                                .foregroundColor(.red)
                        }
                        Text(group.explanation)
                    }.fixedSize(horizontal:false,vertical:true)
                }
            }
            if group == .blockedImages {
                Section { Text(group.explanation).font(.subheadline).foregroundColor(.secondary) }
            } else if values.count > 6 || !filter.isEmpty {
                Section {
                    Label {
                        TextField(tr("Найти в списке","Find in list"),text:$filter)
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                    } icon: { Image(systemName:"magnifyingglass").foregroundColor(.secondary) }
                }
            }
            Section {
                if rows.isEmpty {
                    Text(!values.isEmpty ? tr("Нет совпадений","No matches"):tr("Список пуст","Nothing here yet"))
                        .foregroundColor(.secondary)
                }
                ForEach(rows,id:\.self) { s in
                    if group == .blockedImages {
                        SettingValue {
                            HStack(spacing:12) {
                                if let thumb = Visible.blockedPreviews.object(forKey:s as NSString) {
                                    Image(uiImage:thumb).resizable().scaledToFit().frame(width:42,height:42).cornerRadius(7)
                                } else {
                                    Image(systemName:"photo").font(.system(size:18)).foregroundColor(.secondary)
                                        .frame(width:42,height:42).background(Color.secondary.opacity(0.1),in:RoundedRectangle(cornerRadius:7))
                                }
                                let rank = (values.firstIndex(of:s) ?? 0)+1
                                Text(tr("Изображение \(rank)","Image \(rank)"))
                            }
                        } value: {
                            Button { remove([s]) } label: {
                                Text(tr("Вернуть","Unblock")).frame(minHeight:44)
                            }.buttonStyle(.borderless)
                        }
                    } else { Text(s) }
                }.onDelete { indexes in remove(indexes.map { rows[$0] }) }
            } header: {
                SettingValue {
                    Text("\(values.count) / 500").monospacedDigit()
                } value: {
                    if !values.isEmpty {
                        Button(role:.destructive) { clear = true } label: {
                            Text(tr("Очистить","Clear")).textCase(nil).frame(minHeight:44)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(group.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.primaryAction) { EditButton() } }
        .confirmationDialog(tr("Очистить список?","Clear this list?"),isPresented:$clear,titleVisibility:.visible) {
            Button(tr("Удалить все записи","Remove all entries"),role:.destructive) { remove(values) }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        }
    }
    private func add() {
        let pending = additions
        guard !pending.isEmpty else { return }
        var c = model.config
        if group == .authors || group == .alwaysShow {
            let other: Group = group == .authors ? .alwaysShow:.authors
            let names = Set(pending.map(account))
            c[other].removeAll { names.contains(account($0)) }
        }
        c[group] = values + pending
        model.config = c
        guard model.config[group] == c[group] else { return }
        entry = ""
        filter = ""
        focused = true
    }
    private func remove(_ pending:[String]) {
        if group == .blockedImages {
            for s in pending { Visible.blockedPreviews.removeObject(forKey:s as NSString) }
        }
        let keys = Set(pending)
        model.config[group] = values.filter { !keys.contains($0) }
        if values.isEmpty { filter = "" }
    }
}

struct DataSettings: View {
    @ObservedObject var model = Model.shared
    @State private var exporting = false
    @State private var importing = false
    @State private var payload: Payload?
    @State private var proposed: Settings?
    @State private var offer = false
    @State private var reading = false
    @State private var reset = false
    @State private var fileFailed = false
    @State private var importFailure = false
    var body: some View {
        SettingsPage {
            Card(tr("Язык JerkTok","JerkTok language")) {
                ForEach(LocaleChoice.allCases,id:\.self) { option in
                    if option != .auto { Divider() }
                    let selected = option == model.config.language
                    Button { model.config.language = option } label: {
                        HStack(spacing:12) {
                            if option == .auto { Image(systemName:"globe").font(.system(size:17)).frame(width:22) }
                            Text(language(option))
                            Spacer()
                            if selected { Image(systemName:"checkmark").font(.system(size:17,weight:.semibold)).foregroundColor(model.config.readableTint) }
                        }.frame(minHeight:51).foregroundColor(.primary).contentShape(Rectangle())
                    }.buttonStyle(RowPress()).accessibilityAddTraits(selected ? .isSelected:[])
                }
            }.indexed("language")
            Card(tr("Перенос настроек","Transfer settings")) {
                if reading {
                    HStack(spacing:12) {
                        ProgressView().frame(width:22)
                        Text(tr("Чтение файла…","Reading file…"))
                    }.frame(minHeight:52)
                } else {
                    row(tr("Импорт из файла","Import from file"),symbol:"square.and.arrow.down") { importing = true }
                }
                Divider().padding(.leading,34)
                row(tr("Экспорт в файл","Export to file"),symbol:"square.and.arrow.up") {
                    do { payload = Payload(try model.config.encode()); exporting = true }
                    catch { importFailure = false; fileFailed = true }
                }.disabled(reading)
            }.indexed("transfer")
            Note(tr("В файл входят настройки и фильтры. История чатов, блокировки и выбор режима DrummerDuck остаются на устройстве.",
                    "The file includes preferences and filters. Chat history, chat locks and your DrummerDuck choice stay on this device."))
            Card {
                NavigationLink { Installation() } label: {
                    HStack(spacing:12) {
                        Image(systemName:"key").font(.system(size:17)).frame(width:22)
                        Text(tr("Установка и вход","Installation and sign-in"))
                        Spacer()
                        NextArrow()
                    }.frame(minHeight:52).contentShape(Rectangle()).foregroundColor(.primary)
                }.buttonStyle(RowPress())
            }.indexed("installation")
            Card {
                Button(role:.destructive) { reset = true } label: {
                    HStack(spacing:12) {
                        Image(systemName:"arrow.counterclockwise").font(.system(size:17)).frame(width:22)
                        Text(tr("Сбросить настройки","Reset settings"))
                        Spacer()
                    }.frame(minHeight:52).foregroundColor(.red).contentShape(Rectangle())
                }.buttonStyle(RowPress())
            }.indexed("reset")
            Text("JerkTok 1.0.0 (5)  ·  TikTok 48.3.0")
                .font(.footnote.monospacedDigit()).foregroundColor(.secondary).frame(maxWidth:.infinity)
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let error):
                if !cancelled(error) { importFailure = true; fileFailed = true }
            }
        }
        .fileExporter(isPresented:$exporting,document:payload,contentType:.json,defaultFilename:"JerkTok-settings") {
            if case .failure(let error) = $0, !cancelled(error) { importFailure = false; fileFailed = true }
            payload = nil
        }
        .alert(tr("Импортировать настройки?","Import settings?"),isPresented:$offer,presenting:proposed) { values in
            Button(tr("Заменить","Replace"),role:.destructive) { apply(values) }
            Button(tr("Отмена","Cancel"),role:.cancel) { proposed = nil }
        } message: { values in
            let count = values.enabled.count
            let lists = values.lists.values.filter { !$0.isEmpty }.count
            Text(tr("Активных переключателей — \(count). Списков — \(lists). Текущие настройки JerkTok будут заменены.",
                    "\(count) switches enabled, \(lists) lists. These values will replace your current JerkTok settings."))
        }
        .confirmationDialog(tr("Сбросить настройки JerkTok?","Reset JerkTok settings?"),
                            isPresented:$reset,titleVisibility:.visible) {
            Button(tr("Сбросить","Reset"),role:.destructive) {
                model.videoBackup = .ask
                apply(Settings())
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        } message: {
            Text(tr("Настройки вернутся к исходным. Для DrummerDuck снова потребуется согласие перед каждой загрузкой. История, блокировки чатов и настройки аккаунта TikTok сохранятся.",
                    "Preferences return to defaults. JerkTok will ask before each DrummerDuck request. Chat history, chat locks and TikTok account settings stay as they are."))
        }
        .alert(tr("Не удалось обработать файл","Couldn’t process file"),isPresented:$fileFailed) {
            Button("OK") {}
        } message: {
            Text(importFailure
                ? tr("Для импорта выберите файл настроек JerkTok в формате JSON размером до 1 МБ.",
                     "For import, choose a JerkTok JSON settings file up to 1 MB.")
                : tr("Проверьте свободное место и выберите другую папку в «Файлах».",
                     "Check your available storage and choose another folder in Files."))
        }
    }
    private func load(_ url:URL) {
        reading = true
        Task {
            do {
                let values = try await Task.detached(priority:.userInitiated) {
                    try Settings.decode(readLocal(url,max:1_048_576))
                }.value
                proposed = values
                offer = true
            } catch {
                if !cancelled(error) { importFailure = true; fileFailed = true }
            }
            reading = false
        }
    }
    private func cancelled(_ error: Error) -> Bool {
        let value = error as NSError
        return value.domain == NSCocoaErrorDomain && value.code == NSUserCancelledError
    }
    private func language(_ choice: LocaleChoice) -> String {
        switch choice {
        case .auto: return tr("Как на устройстве","Use device language")
        case .ru: return "Русский"
        case .en: return "English"
        }
    }
    private func row(_ title: String,symbol: String,run: @escaping () -> Void) -> some View {
        Button(action:run) {
            HStack(spacing:12) {
                Image(systemName:symbol).font(.system(size:17)).frame(width:22)
                Text(title)
                Spacer()
            }.frame(minHeight:52).foregroundColor(.primary).contentShape(Rectangle())
        }.buttonStyle(RowPress())
    }
    private func apply(_ value: Settings) {
        Visible.blockedPreviews.removeAllObjects()
        model.config = value
        proposed = nil
    }
}
