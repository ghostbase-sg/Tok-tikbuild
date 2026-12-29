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
                Text(title ?? group.title).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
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
        case .exceptions: return tr("Показывать репосты этих людей. Другие фильтры действуют.",
                                    "Keep reposts by these people. Other filters still apply.")
        case .mutedCommenters: return tr("Комментарии этих пользователей будут скрыты только в JerkTok.",
                                         "Hide these users’ comments in JerkTok only.")
        case .tags: return tr("Совпадение по целому хештегу. «#море» не скроет «#морепродукты».",
                              "Matches the entire hashtag. #sea won’t hide #seafood.")
        case .blockedImages: return tr("Чтобы скрыть фото или стикер, нажмите ••• у комментария и выберите блокировку.",
                                       "To hide a photo or sticker, tap ••• on the comment and choose Block.")
        case .words,.commentWords:
            return tr("Регистр не важен. Разделяйте фразы запятыми или переносами строк.",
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
    @State private var editing:EditMode = .inactive
    @State private var filter = ""
    @State private var clear = false
    @State private var pendingRemoval = [String]()
    @State private var history = [Removal]()
    @FocusState private var focused: Bool
    private struct Removal {
        let before, after:[String]
        let query:String
        let previews:[String:UIImage]
    }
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
        let searching = !normal(filter).isEmpty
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
                        }.buttonStyle(.borderless)
                            .accessibilityLabel(pending > 1 ? tr("Добавить (\(pending))","Add (\(pending))"):tr("Добавить","Add"))
                            .disabled(pending == 0)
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
                Section {
                    Text(model.config[.blockMedia] ? group.explanation:
                         tr("Чтобы скрывать фото и стикеры, включите «\(Flag.blockMedia.title)».",
                            "To hide photos and stickers, turn on “\(Flag.blockMedia.title)”."))
                        .tokFont(14).foregroundColor(TokPalette.detail).fixedSize(horizontal:false,vertical:true)
                }
            } else if values.count > 6 || !filter.isEmpty {
                Section {
                    HStack(spacing:10) {
                        Image(systemName:"magnifyingglass").foregroundColor(.secondary).accessibilityHidden(true)
                        TextField(tr("Найти в списке","Find in list"),text:$filter)
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                            .submitLabel(.search)
                        if !filter.isEmpty {
                            Button { filter = "" } label: {
                                Image(systemName:"xmark.circle.fill").foregroundColor(.secondary)
                                    .frame(width:44,height:44).contentShape(Rectangle())
                            }.buttonStyle(.borderless).accessibilityLabel(tr("Очистить поиск","Clear search"))
                        }
                    }.frame(minHeight:44)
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
                }.onDelete { indexes in
                    remove(indexes.compactMap { rows.indices.contains($0) ? rows[$0]:nil })
                }
            } header: {
                SettingValue {
                    Text(searching ? tr("\(rows.count) из \(values.count)","\(rows.count) of \(values.count)"):
                        "\(values.count) / 500").monospacedDigit().textCase(nil)
                } value: {
                    if !rows.isEmpty {
                        Button(role:.destructive) {
                            pendingRemoval = rows
                            clear = true
                        } label: {
                            Text(searching ? tr("Удалить найденные","Remove matches"):tr("Очистить","Clear"))
                                .textCase(nil).frame(minHeight:44)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .settingsListSurface()
        .environment(\.editMode,$editing)
        .settingsHeader(group.title) {
            if history.last?.after == values {
                Button(action:undo) {
                    Image(systemName:"arrow.uturn.backward").frame(minWidth:44,minHeight:44)
                }
                .accessibilityLabel(tr("Отменить удаление","Undo deletion"))
                .accessibilityIdentifier("JerkTok.filter.undo")
            }
            if !values.isEmpty {
                Button {
                    withAnimation { editing = editing.isEditing ? .inactive:.active }
                } label: {
                    Image(systemName:editing.isEditing ? "checkmark":"pencil")
                        .font(.system(size:18,weight:.medium))
                        .frame(width:44,height:44,alignment:.trailing).contentShape(Rectangle())
                }.accessibilityLabel(editing.isEditing ? tr("Готово","Done"):tr("Изменить","Edit"))
            }
        }
        .onChange(of:values.isEmpty) { if $0 { editing = .inactive } }
        .confirmationDialog(searching ? tr("Удалить только найденные записи?","Remove only the matching entries?"):
                                tr("Очистить список?","Clear this list?"),isPresented:$clear,titleVisibility:.visible) {
            Button(tr("Удалить (\(pendingRemoval.count))","Remove (\(pendingRemoval.count))"),role:.destructive) {
                remove(pendingRemoval)
                pendingRemoval = []
            }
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
        history.removeAll()
        entry = ""
        filter = ""
        focused = true
    }
    private func remove(_ pending:[String]) {
        let before = values
        let keys = Set(pending)
        let after = before.filter { !keys.contains($0) }
        guard before != after else { return }
        model.config[group] = after
        guard values == after else { return }
        var previews = [String:UIImage]()
        if group == .blockedImages {
            for key in keys {
                previews[key] = Visible.blockedPreviews.object(forKey:key as NSString)
                Visible.blockedPreviews.removeObject(forKey:key as NSString)
            }
        }
        // Keep only this editor's recent changes in memory. An unrelated
        // change to this list must never be replaced by an old snapshot.
        if history.last?.after != before { history.removeAll() }
        if history.count == 5 { history.removeFirst() }
        history.append(Removal(before:before,after:after,query:filter,previews:previews))
        if filtered.isEmpty { filter = "" }
        UIImpactFeedbackGenerator(style:.soft).impactOccurred()
        if UIAccessibility.isVoiceOverRunning {
            let count = before.count-after.count
            UIAccessibility.post(notification:.announcement,argument:
                tr("Удалено \(count). Кнопка отмены вверху.","Removed \(count). Undo is in the toolbar."))
        }
    }
    private func undo() {
        guard let last = history.last, last.after == values else { return }
        model.config[group] = last.before
        guard values == last.before else { return }
        for (key,image) in last.previews { Visible.blockedPreviews.setObject(image,forKey:key as NSString) }
        history.removeLast()
        if filter.isEmpty { filter = last.query }
        UISelectionFeedbackGenerator().selectionChanged()
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification:.announcement,argument:tr("Удаление отменено","Deletion undone"))
        }
    }
}

extension Settings {
    // Usernames, keywords and blocked image identifiers are kept separate
    // from tab order and visibility, which are part of the layout.
    private static let personalGroups = Group.allCases.filter { ![Group.tabOrder,.hiddenTabs,.topTabs].contains($0) }
    var personalListCount:Int { Self.personalGroups.filter { !self[$0].isEmpty }.count }
    func replacingPersonalLists(with other:Settings) -> Settings {
        var result = self
        for group in Self.personalGroups { result.lists[group.rawValue] = other.lists[group.rawValue] }
        return result
    }
}

struct DataSettings: View {
    @ObservedObject var model = Model.shared
    @State private var exporting = false
    @State private var importing = false
    @State private var payload: Payload?
    @State private var fileName = "JerkTok-settings"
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
                    Button { if !selected { model.config.language = option } } label: {
                        HStack(spacing:12) {
                            Text(language(option)).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                            Spacer()
                            if selected {
                                Image(systemName:"checkmark").font(.system(size:17,weight:.semibold))
                                    .foregroundColor(model.config.readableTint).accessibilityHidden(true)
                            }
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
                exportRow.disabled(reading)
            }.indexed("transfer")
            Note(model.config.personalListCount > 0
                ? tr("«Без личных списков» исключает ники, фильтры и заблокированные изображения. История и блокировки чатов всегда остаются на устройстве.",
                     "Without personal lists omits usernames, filters and blocked images. Chat history and locks always stay on this device.")
                : tr("В файл входят настройки и оформление. История и блокировки чатов остаются на устройстве.",
                     "Exports include preferences and appearance. Chat history and locks stay on this device."))
            Card {
                NavigationLink {
                    Installation().settingsListSurface().settingsHeader(tr("Установка и вход","Installation and sign-in"))
                } label: {
                    HStack(spacing:12) {
                        Text(tr("Установка и вход","Installation and sign-in")).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        NextArrow()
                    }.frame(minHeight:52).contentShape(Rectangle()).foregroundColor(.primary)
                }.buttonStyle(RowPress()).indexed("installation")
                Divider()
                Button(role:.destructive) { reset = true } label: {
                    HStack(spacing:12) {
                        Text(tr("Сбросить настройки","Reset settings")).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                    }.frame(minHeight:52).foregroundColor(.red).contentShape(Rectangle())
                }.buttonStyle(RowPress()).indexed("reset")
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let error):
                if !cancelled(error) { importFailure = true; fileFailed = true }
            }
        }
        .fileExporter(isPresented:$exporting,document:payload,contentType:.json,defaultFilename:fileName) {
            if case .failure(let error) = $0, !cancelled(error) { importFailure = false; fileFailed = true }
            payload = nil
        }
        .alert(tr("Импортировать настройки?","Import settings?"),isPresented:$offer,presenting:proposed) { values in
            if model.config.personalListCount + values.personalListCount > 0 {
                Button(model.config.personalListCount > 0
                        ? tr("Применить и оставить мои списки","Apply and keep my lists")
                        : tr("Без личных списков","Without personal lists")) {
                    apply(values.replacingPersonalLists(with:model.config))
                }
            }
            Button(tr("Заменить всё","Replace all"),role:.destructive) { apply(values) }
            Button(tr("Отмена","Cancel"),role:.cancel) { proposed = nil }
        } message: { values in
            let count = values.enabled.count
            let lists = values.personalListCount
            Text(tr("В файле включено \(count) настроек. Личных списков — \(lists). «Заменить всё» удалит текущие настройки и списки.",
                    "This file has \(count) enabled switches and \(lists) personal lists. Replace all overwrites your settings and lists."))
        }
        .confirmationDialog(tr("Сбросить настройки JerkTok?","Reset JerkTok settings?"),
                            isPresented:$reset,titleVisibility:.visible) {
            Button(tr("Сбросить","Reset"),role:.destructive) {
                apply(Settings())
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        } message: {
            Text(tr("Настройки вернутся к исходным. История, блокировки чатов и настройки аккаунта TikTok сохранятся.",
                    "Preferences return to defaults. Chat history, chat locks and TikTok account settings stay as they are."))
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
    @ViewBuilder private var exportRow:some View {
        let title = tr("Экспорт в файл","Export to file")
        if model.config.personalListCount > 0 {
            Menu {
                Button { export(includePersonal:false) } label: {
                    Label(tr("Без личных списков","Without personal lists"),systemImage:"person.crop.circle.badge.minus")
                }
                Button { export(includePersonal:true) } label: {
                    Label(tr("Включая личные списки","Include personal lists"),systemImage:"doc.on.doc")
                }
            } label: {
                HStack(spacing:12) {
                    Image(systemName:"square.and.arrow.up").font(.system(size:17)).frame(width:22)
                    Text(title).multilineTextAlignment(.leading)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:12,weight:.semibold))
                        .foregroundColor(.secondary).accessibilityHidden(true)
                }.frame(minHeight:52).contentShape(Rectangle()).foregroundColor(.primary)
            }.buttonStyle(RowPress())
        } else {
            row(title,symbol:"square.and.arrow.up") { export(includePersonal:false) }
        }
    }
    private func export(includePersonal:Bool) {
        let current = model.config
        let output = includePersonal ? current:current.replacingPersonalLists(with:Settings())
        do {
            fileName = !includePersonal && current.personalListCount > 0 ? "JerkTok-preset":"JerkTok-settings"
            payload = Payload(try output.encode())
            exporting = true
        } catch { importFailure = false; fileFailed = true }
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
                Text(title).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                Spacer()
            }.frame(minHeight:52).foregroundColor(.primary).contentShape(Rectangle())
        }.buttonStyle(RowPress())
    }
    private func apply(_ value: Settings) {
        let previous = model.config[.blockedImages]
        model.config = value
        let remaining = Set(model.config[.blockedImages])
        for key in previous where !remaining.contains(key) {
            Visible.blockedPreviews.removeObject(forKey:key as NSString)
        }
        proposed = nil
    }
}
