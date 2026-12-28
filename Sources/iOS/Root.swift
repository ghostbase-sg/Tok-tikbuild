import SwiftUI
import UniformTypeIdentifiers

extension Panel {
    var flags: [Flag] {
        switch self {
        case .privacy: return [.ghost,.profiles,.posts,.active,.read]
        case .inbox: return [.keepText,.exactTime,.lockChats,.markRead]
        case .feed: return [.ads,.live,.shop,.ai,.accounts,.reposts,.noRefresh,.noDouble,.holdFiltered,.filterShortcuts,.exactWords]
        case .confirm: return [.likeVideo,.likeComment,.follow,.unfollow,.repost,.comment,.send,.favorite]
        case .player: return [.progress,.remember,.background,.pip,.stopStories,.speedMenu]
        case .media: return [.saveMedia,.saveAudio,.saveImages,.quickSave,.toolsOnLeft]
        case .discussion: return [.copyText,.searchComments,.blockMedia,.expand,.noShift]
        case .look: return [.dock,.glass,.centered,.noTitles,.oled,.hideTako,.hideSearch,.hideLive,.profileStats]
        case .overlays: return [.likes,.comments,.saves,.shares,.author,.description,.music,.likeCount,.commentCount,.saveCount,.shareCount]
        case .links: return [.links,.date,.region,.copyCaption]
        case .prefs: return []
        }
    }
    var groups: [Group] {
        switch self {
        case .feed: return [.words,.tags,.authors,.exceptions,.alwaysShow]
        case .discussion: return [.commentWords,.blockedImages]
        case .look: return [.topTabs,.hiddenTabs,.tabOrder,.myHandle]
        default: return []
        }
    }
    var keywords: String {
        switch self {
        case .look: return "аватар форма печенье обводка акцент цвет avatar cookie shape ring accent"
        case .media: return "без водяного знака сохранить аудио фото обложка качество видео download save no watermark audio photo cover quality video"
        case .inbox: return "face id время история удалённые антиудаление date time deleted anti-delete"
        case .discussion: return "поиск прозрачность копировать search opacity copy"
        case .prefs: return "импорт экспорт сброс язык установка вход авторизация связка ключей диагностика журнал import export reset language login sign-in installation bundle id keychain diagnostics log"
        case .player: return "pip скорость картинка в картинке speed"
        case .privacy: return "приватность невидимка онлайн privacy online"
        default: return ""
        }
    }
    @ViewBuilder func page() -> some View {
        switch self {
        case .look: AppearanceView()
        case .prefs: DataSettings()
        case .privacy: PrivacyView()
        case .media: DownloadSettings()
        default: RulesPage(panel:self)
        }
    }
}

private struct CanvasColor: View {
    @ObservedObject var model = Model.shared
    @Environment(\.colorScheme) var scheme
    var body: some View {
        (scheme == .dark ? (model.config[.oled] ? Color.black:Color(white:0.065)):Color(white:0.955)).ignoresSafeArea()
    }
}

struct SettingsPage<Content:View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView(showsIndicators:false) {
            VStack(alignment:.leading,spacing:17,content:content)
                .padding(.horizontal,16).padding(.top,16).padding(.bottom,34)
        }.background(CanvasColor())
    }
}

struct Card<Content: View>: View {
    let title: String?
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) var scheme
    init(_ title: String? = nil,@ViewBuilder content:@escaping () -> Content) {
        self.title = title
        self.content = content
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if let title {
                Text(title).font(Font(TypeScale.text(14,weight:600))).foregroundColor(.secondary)
                    .padding(.horizontal,4).accessibilityAddTraits(.isHeader)
            }
            VStack(alignment:.leading,spacing:0,content:content)
                .font(Font(TypeScale.text(16,weight:450))).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,16).padding(.vertical,2)
                .background(scheme == .dark ? Color(white:0.13):.white,in:RoundedRectangle(cornerRadius:12,style:.continuous))
        }
    }
}
struct Note: View {
    let text: String
    init(_ text:String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true).padding(.horizontal,4) }
}

struct SettingLine: View {
    @ObservedObject var model = Model.shared
    let flag: Flag
    let symbol: String?
    let hint: String?
    init(_ flag: Flag,symbol:String? = nil,hint:String? = nil) { self.flag = flag; self.symbol = symbol; self.hint = hint }
    var body: some View {
        Toggle(isOn:model.toggle(flag)) {
            HStack(spacing:12) {
                if let symbol { Image(systemName:symbol).frame(width:22) }
                VStack(alignment:.leading,spacing:3) {
                    Text(flag.title).fixedSize(horizontal:false,vertical:true)
                    if let hint { Text(hint).font(.footnote).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true) }
                }
            }.padding(.vertical,10)
        }.frame(minHeight:53).tint(model.config.accent.color)
    }
}
struct Switches: View {
    let flags:[Flag]
    init(_ options:[Flag]) { flags = options }
    var body: some View { ForEach(flags,id:\.self) { SettingLine($0) } }
}

struct NextArrow: View {
    var body: some View {
        Image(systemName:"chevron.right").font(.system(size:14,weight:.medium)).foregroundColor(.secondary.opacity(0.7))
    }
}
private struct RowPress: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.46:1)
            .scaleEffect(configuration.isPressed ? 0.986:1).animation(.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
struct MainPage: View {
    @ObservedObject var model = Model.shared
    @State private var query = ""
    var body: some View {
        SettingsPage {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundColor(.secondary)
                TextField(tr("Поиск по настройкам","Search settings"),text:$query)
                    .submitLabel(.search).textInputAutocapitalization(.never).disableAutocorrection(true)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName:"xmark.circle.fill").foregroundColor(.secondary) }
                        .accessibilityLabel(tr("Очистить","Clear"))
                }
            }.padding(.horizontal,12).frame(minHeight:42)
                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            if normal(query).isEmpty {
                Card(tr("Конфиденциальность","Privacy")) {
                    link(.privacy,value:model.config[.ghost] ? tr("Вкл.","On"):tr("Выкл.","Off"))
                    link(.inbox)
                    link(.confirm)
                }
                Card(tr("Контент","Content")) {
                    link(.feed)
                    link(.discussion)
                    link(.player)
                    link(.media)
                }
                Card(tr("Интерфейс и приложение","Display and app")) {
                    link(.look)
                    link(.overlays)
                    link(.links)
                    link(.prefs,value:model.config.language == .auto ? tr("Авто","Auto"):model.config.language.rawValue.uppercased())
                }
                Text("JerkTok 1.0.0  ·  " + tr("Сборка 5","Build 5"))
                    .font(.footnote.monospacedDigit()).foregroundColor(.secondary).frame(maxWidth:.infinity)
            } else {
                let hits = Panel.allCases.filter { panel in
                    ([panel.title,panel.keywords] + panel.flags.map(\.title) + panel.groups.map(\.title)).contains { normal($0).contains(normal(query)) }
                }
                if hits.isEmpty { Note(tr("Совпадений нет","No results")) }
                else {
                    Card {
                        ForEach(hits,id:\.self) { panel in
                            let labels = (panel.flags.map(\.title)+panel.groups.map(\.title)).filter { normal($0).contains(normal(query)) }
                            link(panel,subtitle:labels.joined(separator:" · "))
                        }
                    }
                }
            }
        }
    }
    private func link(_ p:Panel,value:String = "",subtitle:String = "") -> some View {
        NavigationLink {
            p.page().navigationTitle(p.title).navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing:13) {
                Image(systemName:p.icon).font(.system(size:19,weight:.regular)).frame(width:23)
                VStack(alignment:.leading,spacing:3) {
                    Text(p.title)
                    if !subtitle.isEmpty { Text(subtitle).font(.footnote).foregroundColor(.secondary).lineLimit(3) }
                }
                Spacer(minLength:4)
                if !value.isEmpty { Text(value).font(.subheadline).foregroundColor(.secondary) }
                NextArrow()
            }.padding(.vertical,8).frame(minHeight:51).contentShape(Rectangle()).foregroundColor(.primary)
        }.buttonStyle(RowPress())
    }
}

struct Root: View {
    @ObservedObject var model = Model.shared
    @Environment(\.dismiss) var dismiss
    var page: Panel? = nil
    var body: some View {
        NavigationView {
            SwiftUI.Group {
                if let page { page.page() } else { MainPage() }
            }
            .navigationTitle(page?.title ?? "JerkTok").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.navigationBarLeading) {
                Button { dismiss() } label: {
                    Image(systemName:"chevron.left").font(.system(size:18,weight:.semibold)).foregroundColor(.primary)
                }.accessibilityLabel(tr("Назад","Back"))
            } }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale,Locale(identifier:model.ru ? "ru":"en"))
        .tint(model.config.accent.color)
    }
}

struct RulesPage: View {
    let panel: Panel
    @ObservedObject var model = Model.shared
    @State private var erase = false
    @State private var failed = false
    var body: some View {
        SettingsPage {
            switch panel {
            case .feed:
                Card(tr("Пропускать в ленте","Skip in feed")) {
                    Switches([.ads,.live,.shop,.ai,.accounts,.reposts])
                    if model.config[.reposts] { ListLink(.exceptions) }
                }
                Card { ListLink(.words); ListLink(.tags); ListLink(.authors); ListLink(.alwaysShow) }
                Card { Switches([.holdFiltered,.filterShortcuts,.exactWords]) }
                Card(tr("Жесты","Gestures")) { Switches([.noRefresh,.noDouble]) }
            case .overlays:
                Card { SettingLine(.focusMode) }
                Card(tr("Скрыть элементы","Hide controls")) { Switches(Array(panel.flags.prefix(7))) }
                Card { Switches([.hideAvatar,.hideFollow,.hideDisc,.hideLocation,.hideRepost]) }
                Card(tr("Скрыть счётчики","Hide counts")) { Switches(Array(panel.flags.suffix(4))) }
            case .confirm:
                Card(tr("Запрашивать подтверждение","Ask for confirmation")) { Switches([.likeVideo,.likeComment,.favorite,.repost]) }
                Card { Switches([.follow,.unfollow,.comment,.send]) }
            case .inbox:
                Card("Anti-Delete") {
                    SettingLine(.keepText,symbol:"clock.arrow.circlepath")
                    SettingLine(.exactTime)
                }
                Note(tr("Сохраняются только показанные обычные текстовые сообщения, до 1 500 на устройстве. После отзыва нажмите на отметку в чате. История доступна через меню диалога.",
                        "Up to 1,500 viewed, non-disappearing text messages stay on this device. Tap the deleted label after a recall. History is in the chat menu."))
                Card {
                    SettingLine(.markRead,hint:tr("Для загруженных диалогов во входящих","For loaded conversations in the inbox"))
                    SettingLine(.lockChats,symbol:"faceid",hint:tr("Выбор в меню диалога","Choose chats in the conversation menu"))
                }
                Note(tr("Блокировка закрывает экран диалога. Уведомления и превью остаются видимыми. Уже закрытые диалоги разблокируются по отдельности.",
                        "Locks the conversation screen. Notifications and previews remain visible. Unlock previously locked chats individually."))
                Card {
                    Button(tr("Удалить сохранённый текст","Clear saved messages"),role:.destructive) { erase = true }.frame(minHeight:50)
                }
            case .player:
                Card(tr("Скорость","Speed")) {
                    HStack {
                        Text(String(format:"%.3g×",model.config.speed)).font(.title2.weight(.bold)).monospacedDigit()
                        Spacer()
                        Button(tr("Обычная","Normal")) { model.config.speed = 1 }
                    }.frame(minHeight:48)
                    Slider(value:$model.config.speed,in:0.25...3,step:0.25).accessibilityLabel(tr("Скорость","Speed"))
                    SettingLine(.remember)
                    SettingLine(.speedMenu)
                }
                Card { Switches([.progress,.background,.pip,.stopStories]) }
                Note(tr("Фон и PiP зависят от плеера текущего видео и разрешений TikTok.","Background and PiP depend on the current video player and TikTok permissions."))
            case .discussion:
                Card { Switches([.copyText,.searchComments,.expand,.noShift]) }
                Card {
                    ListLink(.commentWords)
                    SettingLine(.blockMedia)
                    if model.config[.blockMedia] || !model.config[.blockedImages].isEmpty { ListLink(.blockedImages) }
                }
                Card {
                    HStack { Text(tr("Непрозрачность","Opacity")); Spacer(); Text(model.config.opacity,format:.percent).monospacedDigit() }.padding(.top,14)
                    Slider(value:$model.config.opacity,in:0.15...1,step:0.05).padding(.bottom,12).accessibilityLabel(tr("Непрозрачность","Opacity"))
                }
                Note(tr("Удерживайте комментарий, чтобы скопировать текст или скрыть изображение.","Press and hold a comment to copy its text or block an image."))
            case .links:
                Card { Switches(panel.flags) }
                Note(tr("Время берётся из публикации. Регион определяется по метке TikTok и может отличаться от страны съёмки.",
                        "Time comes from the post. TikTok’s region label may differ from the filming location."))
            default: EmptyView()
            }
        }
        .animation(.easeInOut(duration:0.21),value:model.config[.reposts])
        .animation(.easeInOut(duration:0.21),value:model.config[.blockMedia])
        .confirmationDialog(tr("Удалить историю всех диалогов на этом устройстве?","Clear all saved conversations on this device?"),isPresented:$erase,titleVisibility:.visible) {
            Button(tr("Удалить","Delete"),role:.destructive) {
                Task { do { try await TextCache.store.erase() } catch { failed = true } }
            }
        }
        .alert(tr("Не удалось удалить историю","Could not clear history"),isPresented:$failed) { Button("OK") {} }
    }
}

struct ListLink: View {
    @ObservedObject var model = Model.shared
    let group: Group
    init(_ group: Group) { self.group = group }
    var body: some View {
        NavigationLink { EditList(group:group) } label: {
            HStack(spacing:9) {
                Text(group.title)
                Spacer()
                Text("\(model.config[group].count)").foregroundColor(.secondary).monospacedDigit()
                NextArrow()
            }.foregroundColor(.primary).frame(minHeight:52).contentShape(Rectangle())
        }.buttonStyle(RowPress())
    }
}
struct EditList: View {
    @ObservedObject var model = Model.shared
    let group: Group
    @State private var entry = ""
    var body: some View {
        let values = model.config[group]
        Form {
            if group != .blockedImages {
                Section {
                    HStack {
                        TextField(tr("Новая запись","New entry"),text:$entry)
                            .textInputAutocapitalization(.never).disableAutocorrection(true).onSubmit(add)
                        Button(action:add) { Image(systemName:"plus.circle.fill").font(.title2) }
                            .buttonStyle(.borderless).accessibilityLabel(tr("Добавить","Add"))
                            .disabled(!canAdd)
                    }
                } footer: {
                    if [.hiddenTabs,.topTabs,.tabOrder].contains(group) {
                        Text(tr("Введите точные названия вкладок на языке приложения. Чтобы изменить порядок, нажмите «Править».","Enter exact tab titles in the app language. Tap Edit to reorder."))
                    } else { Text(tr("До 500 записей. Регистр не учитывается.","Up to 500 entries. Case insensitive.")) }
                }
            }
            if group == .tabOrder || group == .hiddenTabs {
                Section {
                    ForEach(Array(TabLayout.names.enumerated()),id:\.offset) { _,name in
                        if !values.contains(name) {
                            Button { model.config[group].append(name) } label: { Label(name,systemImage:"plus.circle") }
                        }
                    }
                }
            }
            Section {
                if values.isEmpty { Text(tr("Список пуст","Empty list")).foregroundColor(.secondary) }
                ForEach(values,id:\.self) { s in
                    if group == .blockedImages {
                        HStack(spacing:12) {
                            if let thumb = Visible.blockedPreviews.object(forKey:s as NSString) {
                                Image(uiImage:thumb).resizable().scaledToFit().frame(width:42,height:42)
                            } else { Image(systemName:"photo").foregroundColor(.secondary) }
                            Text(String(s.prefix(16)) + "…").font(.footnote.monospaced())
                        }
                    }
                    else { Text(s) }
                }.onDelete { indices in
                    if group == .blockedImages {
                        for i in indices { Visible.blockedPreviews.removeObject(forKey:values[i] as NSString) }
                    }
                    model.config[group].remove(atOffsets:indices)
                }
                    .onMove { model.config[group].move(fromOffsets:$0,toOffset:$1) }
            }
        }.navigationTitle(group.title)
            .toolbar { ToolbarItem(placement:.primaryAction) { EditButton() } }
    }
    var canAdd: Bool {
        !normal(entry).isEmpty && entry.count <= 160 && model.config[group].count < 500 &&
        !model.config[group].contains { normal($0) == normal(entry) }
    }
    func add() { if canAdd { model.config[group].append(entry); entry = "" } }
}

struct DataSettings: View {
    @ObservedObject var model = Model.shared
    @State private var exporting = false
    @State private var importing = false
    @State private var payload: Payload?
    @State private var proposed: Settings?
    @State private var action: Int?
    @State private var error = false
    var body: some View {
        Form {
            Section {
                Picker(tr("Язык","Language"),selection:$model.config.language) {
                    Text(tr("Системный","System")).tag(LocaleChoice.auto)
                    Text("Русский").tag(LocaleChoice.ru)
                    Text("English").tag(LocaleChoice.en)
                }
                NavigationLink(destination:Installation()) {
                    Label(tr("Установка и вход","Installation and sign-in"),systemImage:"key")
                }
            }
            Section {
                Button(tr("Импорт настроек","Import settings")) { importing = true }
                Button(tr("Экспорт настроек","Export settings")) {
                    do { payload = Payload(try model.config.encode()); exporting = true } catch { self.error = true }
                }
                Button(tr("Сбросить настройки","Reset settings"),role:.destructive) { proposed = nil; action = 1 }
            } footer: {
                Text(tr("JSON включает списки фильтров. История сообщений хранится отдельно. Сброс не меняет настройки аккаунта TikTok.","JSON includes your filter lists. Message history is separate. Reset does not change TikTok account settings."))
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do { proposed = try Settings.decode(readLocal(result.get(),max:1_048_576)); action = 2 }
            catch { self.error = true }
        }
        .fileExporter(isPresented:$exporting,document:payload,contentType:.json,defaultFilename:"JerkTok-settings") {
            if case .failure = $0 { self.error = true }
        }
        .confirmationDialog(tr("Заменить текущие настройки?","Replace current settings?"),
                            isPresented:Binding(get:{action != nil},set:{ if !$0 { action = nil } }),titleVisibility:.visible) {
            Button(tr("Заменить","Replace"),role:.destructive) {
                Visible.blockedPreviews.removeAllObjects()
                model.config = proposed ?? Settings()
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        }
        .alert(tr("Не удалось обработать файл","Could not process file"),isPresented:$error) { Button("OK") {} }
    }
}
