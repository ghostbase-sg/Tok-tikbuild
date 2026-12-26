import SwiftUI
import UniformTypeIdentifiers

extension Panel {
    var flags: [Flag] {
        switch self {
        case .privacy: return [.ghost,.profiles,.posts,.active,.read]
        case .feed: return [.ads,.live,.shop,.ai,.accounts,.reposts,.noRefresh,.noDouble]
        case .confirm: return [.likeVideo,.likeComment,.follow,.unfollow,.repost,.comment,.send,.favorite]
        case .player: return [.progress,.remember,.background,.stopStories]
        case .discussion: return [.expand]
        case .look: return [.dock,.glass,.centered,.noTitles,.oled,.hideTako,.hideSearch,.hideLive,.profileStats]
        case .overlays: return [.likes,.comments,.saves,.shares,.author,.description,.music,.likeCount,.commentCount,.saveCount,.shareCount]
        default: return []
        }
    }
    var groups: [Group] {
        switch self {
        case .feed: return [.words,.tags,.authors,.exceptions]
        case .discussion: return [.commentWords,.blockedImages]
        case .look: return [.topTabs,.hiddenTabs,.tabOrder]
        default: return []
        }
    }
    var keywords: String {
        switch self {
        case .look: return "аватар форма печенье обводка акцент цвет avatar cookie shape ring accent"
        case .media: return "аудио фото обложка голосовые качество видео audio photo cover quality voice video"
        case .inbox: return "face id время архив удалённые прочитать date time deleted archive read"
        case .discussion: return "поиск прозрачность копировать search opacity copy"
        case .prefs: return "импорт экспорт сброс import export reset"
        case .player: return "pip скорость картинка в картинке speed"
        default: return ""
        }
    }
    @ViewBuilder func page() -> some View {
        switch self {
        case .inbox: InboxView()
        case .media: MediaView()
        case .discussion: DiscussionView()
        case .look: AppearanceView()
        case .links: LinkTools()
        case .prefs: DataSettings()
        case .privacy: PrivacyView()
        case .player: PlayerSettings()
        default: RulePane(panel:self)
        }
    }
}

struct Root: View {
    @ObservedObject var model = Model.shared
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var scheme
    @State private var query = ""
    var body: some View {
        NavigationView {
            List {
                if query.isEmpty {
                    Section {
                        ForEach([Panel.privacy,.inbox,.feed,.confirm],id:\.self) { link($0) }
                    } footer: {
                        Text(Host.supported
                             ? tr("Настройки экрана действуют только на распознанные элементы iOS.","Screen controls apply only to recognized iOS elements.")
                             : tr("Другая сборка. Изменения интерфейса приложения отключены.","Different build. Changes to the host interface are disabled."))
                    }
                    Section {
                        ForEach([Panel.media,.player,.discussion],id:\.self) { link($0) }
                    }
                    Section {
                        ForEach([Panel.look,.overlays,.links,.prefs],id:\.self) { link($0) }
                    } footer: {
                        Text("JerkTok  1.0.0  ·  1").font(.footnote.monospacedDigit()).frame(maxWidth:.infinity).padding(.top,16)
                    }
                } else {
                    let result = Panel.allCases.filter { panel in
                        ([panel.title,panel.keywords] + panel.flags.map(\.title) + panel.groups.map(\.title))
                            .contains { normal($0).contains(normal(query)) }
                    }
                    if result.isEmpty { Text(tr("Ничего не найдено","No results")).foregroundColor(.secondary) }
                    ForEach(result,id:\.self) { panel in
                        let hits = (panel.flags.map(\.title) + panel.groups.map(\.title)).filter { normal($0).contains(normal(query)) }
                        link(panel,subtitle:hits.joined(separator:" · "))
                    }
                }
            }
            .jtBlack(model.config[.oled] && scheme == .dark)
            .listStyle(.insetGrouped)
            .navigationTitle("JerkTok")
            .searchable(text:$query,placement:.navigationBarDrawer(displayMode:.always),prompt:tr("Поиск по настройкам","Search settings"))
            .toolbar { ToolbarItem(placement:.confirmationAction) {
                Button(tr("Готово","Done")) { dismiss() }
            } }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale, Locale(identifier:model.ru ? "ru":"en"))
        .tint(model.config.accent.color)
    }
    private func link(_ p: Panel,subtitle: String = "") -> some View {
        NavigationLink {
            p.page().navigationTitle(p.title).navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing:13) {
                Image(systemName:p.icon.0).font(.system(size:16,weight:.semibold))
                    .foregroundColor(.white).frame(width:31,height:31)
                    .background(LinearGradient(colors:[p.icon.1.opacity(0.78),p.icon.1],startPoint:.topLeading,endPoint:.bottomTrailing),
                                in:RoundedRectangle(cornerRadius:8,style:.continuous))
                VStack(alignment:.leading,spacing:4) {
                    Text(p.title)
                    if !subtitle.isEmpty { Text(subtitle).font(.footnote).foregroundColor(.secondary).lineLimit(3) }
                }
            }.padding(.vertical,4)
        }
    }
}

extension View {
    @ViewBuilder func jtBlack(_ black: Bool) -> some View {
        if #available(iOS 16,*), black { self.scrollContentBackground(.hidden).background(Color.black.ignoresSafeArea()) }
        else { self }
    }
}

struct Switches: View {
    @ObservedObject var model = Model.shared
    let flags: [Flag]
    init(_ choices: [Flag]) { flags = choices }
    var body: some View {
        ForEach(flags,id:\.self) { flag in Toggle(flag.title,isOn:model.toggle(flag)) }
    }
}

struct RulePane: View {
    @ObservedObject var model = Model.shared
    let panel: Panel
    var body: some View {
        Form {
            if panel == .feed {
                Section {
                    Switches([.ads,.live,.shop,.ai,.accounts,.reposts])
                    if model.config[.reposts] { ListLink(.exceptions) }
                } header: { Text(tr("Скрывать в ленте","Hide from feed")) }
                footer: {
                    Text(tr("Совпадения закрываются карточкой с кнопкой просмотра. Если есть исключения, репосты с неизвестным автором остаются видимыми.","Matches are covered with a reveal button. With exceptions, unidentified reposters stay visible."))
                }
                Section { ListLink(.words); ListLink(.tags); ListLink(.authors) }
                Section { Switches([.noRefresh,.noDouble]) }
            } else if panel == .overlays {
                Section { Switches(Array(panel.flags.prefix(7))) } header: { Text(tr("Скрыть элементы","Hide elements")) }
                Section { Switches(Array(panel.flags.suffix(4))) } header: { Text(tr("Скрыть счётчики","Hide counters")) }
            } else {
                Section { Switches(panel.flags) } header: { Text(tr("Спрашивать перед действием","Ask before acting")) }
                footer: { Text(tr("Для распознанных кнопок с явным действием. Другие жесты и нестандартные кнопки могут сработать без запроса.","For identified buttons with an explicit action. Other gestures and custom buttons may bypass confirmation.")) }
            }
        }.animation(.easeInOut(duration:0.22),value:model.config[.reposts])
    }
}

struct ListLink: View {
    @ObservedObject var model = Model.shared
    let group: Group
    init(_ group: Group) { self.group = group }
    var body: some View {
        NavigationLink { EditList(group:group) } label: {
            HStack {
                Text(group.title)
                Spacer()
                Text("\(model.config[group].count)").foregroundColor(.secondary).monospacedDigit()
            }
        }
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
