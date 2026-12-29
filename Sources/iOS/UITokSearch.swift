import SwiftUI

struct SearchEntry: Identifiable {
    let section: Panel
    let label: BilingualLabel
    let key: String?
    let flag: Flag?
    var id: String { section.rawValue + "/" + (key ?? "all") }
    private let title: String
    private let context: String

    init(_ section:Panel,_ key:String?,_ label:BilingualLabel,_ terms:String = "",flag:Flag? = nil) {
        self.section = section
        self.label = label
        self.key = key
        self.flag = flag
        // A pinned switch can have a longer name than the original row.
        // Index both translations once, including after a language change.
        var titles = label.both
        if let aliases = flag?.quickName.both, aliases != titles { titles += " " + aliases }
        self.title = Self.words(titles)
        self.context = Self.words(titles + " " + terms + " " + section.label.both)
    }

    private static func words(_ input:String) -> String {
        let cleaned = normal(input).replacingOccurrences(of:"ё",with:"е")
        return cleaned.components(separatedBy:CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator:" ")
    }
    // A gesture by itself should open the illustrated control first. More
    // specific requests (e.g. speed in the video menu) keep their own target.
    private static let gestures:Set<String> = [
        "тап","коснитесь","тап двумя пальцами","двумя пальцами","два пальца",
        "коснитесь двумя пальцами","видео двумя пальцами","коснитесь видео двумя пальцами","тап по видео двумя пальцами",
        "меню видео","действия на видео","удержать стрелку","удерживайте стрелку","удержание стрелки",
        "two finger tap","two fingers","tap with two fingers","tap the video with two fingers",
        "video menu","post actions","long press","hold the arrow","hold the download arrow"
    ]
    private static let catalog: [SearchEntry] = {
        var list = [SearchEntry]()
        let videos = "водянка водянки без водянок сохранение скачивание скачать видео без водяного знака водяной знак сохранить загрузить вотермарка вотермарки в одно касание удерживать стрелку mp4 no watermark watermark-free download save videos one tap touch hold"
        let actions = " меню видео действия ролика по на жест касание тап коснитесь два пальца двумя пальцами удержать удерживайте удержание стрелку стрелки post video actions menu two finger tap with two fingers touch long press hold the arrow"
        for panel in Panel.allCases {
            let aliases:String
            switch panel {
            case .media: aliases = videos + " поделиться сохранить видео share save video"
            case .overlays: aliases = "элементы на видео видимость убрать интерфейс скрыть счётчики справа кнопки видео overlays hide right buttons icons"
            case .look: aliases = "оформление цвет акцента внешний вид палитра OLED appearance color custom style"
            case .header: aliases = "вкладки сверху лента рекомендации для вас верхние for you top tabs"
            case .dock: aliases = "панель вкладки снизу меню навигация нижние кнопки табы bottom tabs Liquid Glass dock navigation"
            case .avatars: aliases = "форма аватарок аватарка скругление профиль avatar shapes profile"
            default: aliases = ""
            }
            list.append(SearchEntry(panel,nil,panel.label,aliases))
            for f in panel.flags {
                var terms = f.terms
                if f == .saveAudio { terms += " сохранить скачать аудио звук save download audio soundtrack" }
                if f == .links { terms += " скопировать ссылку ссылки отправить без отслеживания share links tracking" }
                if f == .exactWords { terms += " комментарии комментариев фильтры comments comment filters" }
                if panel == .confirm { terms += " подтверждать подтвердить спросить перед confirm ask before" }
                if [.ads,.live,.shop,.accounts,.ai,.reposts].contains(f) {
                    terms += " пропускать скрыть скрывать блокировать hide skip block"
                }
                if [.filterShortcuts,.copyCaption,.speedMenu,.links,.focusMode].contains(f) {
                    terms += actions
                }
                list.append(SearchEntry(panel,f.rawValue,f.label,terms,flag:f))
            }
            for g in panel.groups {
                let more: String
                switch g {
                case .authors: more = "пользователь скрыть заблокировать username creator mute author"
                case .alwaysShow: more = "белый список исключения авторов allowlist whitelist"
                case .words,.commentWords: more = "словарь фильтр ключевые слова phrases filter keywords"
                case .blockedImages: more = "черный список фото стикеров sticker blacklist photos"
                case .myHandle: more = "мой аккаунт мой профиль имя никнейм my account profile handle username"
                case .topTabs: more = "верхняя панель видимость вкладок верхние tab visibility top tabs скрыть для вас подписки друзья hiding for you following friends"
                case .hiddenTabs: more = "видимость вкладок нижняя панель tab visibility скрыть показать вернуть главная друзья профиль вкладки тап коснитесь нижней панели двумя пальцами hide show tabs profile friends tab bar two finger tap with two fingers"
                case .tabOrder: more = "порядок и видимость нижняя панель order and visibility bottom tabs изменить порядок переместить нижние вкладки перестановка reorder dock bar"
                case .tags: more = "хэштег hashtags keywords"
                case .exceptions: more = "разрешить исключения friends reposts exceptions"
                default: more = ""
                }
                list.append(SearchEntry(panel,g.rawValue,g.label,more))
            }
        }
        func add(_ p: Panel,_ id: String,_ ru: String,_ en: String,_ more: String = "") {
            list.append(SearchEntry(p,id,BilingualLabel(ru,en),more))
        }
        add(.look,"theme","Тема","Theme","темы стиль дизайн цвет оформление классика лёд сумерки своя themes classic frost dusk presets custom accent palette")
        add(.look,"accent","Цвет акцента","Accent color","палитра свой выбрать custom rgb hex picker")
        add(.avatars,"shape","Форма аватаров","Avatar shapes","мой другие аватары свое скругление своя аватарка настраиваемый радиус собственные квадрат круг печенье радиус обводка cookie circle square rounded custom avatar my others radius stories live rings")
        add(.dock,"tabScale","Размер значков","Icon size","масштаб нижние кнопки scale buttons")
        add(.dock,"tabSpacing","Интервал между вкладками","Tab spacing","расстояние отступы панель gap")
        add(.dock,"tabIcons","Значки вкладок","Tab icons","нижние нижних стиль иконки контур заливка sf symbols original outline solid glyphs tab bar icons")
        add(.overlays,"allCounts","Все счётчики","All counts","скрыть убрать выключить показать вернуть все счётчики цифры на видео количество hide show restore all counters numbers on videos")
        add(.feed,"duration","Длительность видео","Video length","продолжительность короткие длинные секунды duration short long seconds")
        add(.discussion,"opacity","Прозрачность фона","Background transparency","подложка подложки комментарии непрозрачность прозрачный текст аватары стикеры comment opacity transparent background panel stickers avatars")
        add(.media,"videoQuality","Качество видео","Video quality",videos+" разрешение размер исходник без перекодирования сжатия 720p 1080p resolution original quality source without re-encoding compression")
        add(.media,"saveTo","Место сохранения","Save destination","фото файлы поделиться photos files share downloads")
        add(.media,"videoButton","Стрелка загрузки","Download arrow","три точки старое меню кнопка позиция положение перетащить стрелка three dots ellipsis отступ сверху высота слева справа button drag position height distance from top" + actions)
        add(.player,"speed","Скорость воспроизведения","Playback speed","ускорение замедлить 3x 3х")
        add(.player,"progressWidth","Толщина шкалы времени","Seek bar thickness","толщина полосы progress width")
        add(.prefs,"language","Язык JerkTok","JerkTok language","язык приложения настройки русский английский app language russian english auto ru en")
        add(.prefs,"pins","Быстрый доступ","Quick access","закрепить открепить закрепления булавка пин избранные настройки pin unpin pinned shortcuts favourites favorites")
        add(.prefs,"installation","Установка и вход","Installation and sign-in","диагностика журнал подпись связка ключей login keychain diagnostic log bundle")
        add(.prefs,"transfer","Импорт и экспорт","Import and export","перенос сохранить настройки восстановить поделиться без личных списков скрыть ники фильтры json backup share without personal lists usernames filters")
        add(.prefs,"reset","Сброс настроек","Reset settings","сбросить restore defaults")
        add(.inbox,"eraseMessages","Очистка истории","Clear message history","очистить кеш удалить текст erase clear text cache")
        return list
    }()
    static func find(_ text: String) -> [SearchEntry] {
        let word = words(String(text.prefix(100)))
        let parts = word.split(separator:" ").map(String.init)
        guard !parts.isEmpty else { return [] }
        let needles = parts.map { part -> String in
            // Russian endings change with case and number. Keep short words and
            // literal acronyms intact; exact hits still sort before partial ones.
            guard part.count >= 6, part.allSatisfy({ $0 >= "а" && $0 <= "я" }) else { return part }
            return String(part.dropLast(2))
        }
        var values = [(entry:SearchEntry,score:Int)]()
        for item in catalog {
            guard needles.allSatisfy({ item.context.contains($0) }) else { continue }
            let quality = item.title.hasPrefix(word) ? 80:(item.title.contains(word) ? 70:(parts.allSatisfy({ item.context.contains($0) }) ? 30:15))
            let gesture = item.key == "videoButton" && gestures.contains(word)
            let score = (gesture ? 100:quality) + parts.filter { item.title.contains($0) }.count * 4 + (item.key == nil ? 1:0)
            values.append((item,score))
        }
        return values.sorted { $0.score > $1.score }.map(\.entry)
    }

}

struct SearchResults: View {
    @ObservedObject var model = Model.shared
    let query: String

    private func prerequisite(_ hit:SearchEntry) -> String? {
        let c = model.config
        guard hit.key != nil else { return nil }
        if hit.section == .dock, hit.flag != .dock, !c[.dock] {
            return tr("Включите настройку панели","Enable tab bar customization")
        }
        if hit.section == .privacy, hit.flag != .ghost, !c[.ghost] {
            return tr("Включите Ghost Mode","Turn on Ghost Mode")
        }
        if hit.flag == .tabIndicator, c[.glass] { return tr("Только в классическом стиле","Classic style only") }
        return nil
    }
    var body: some View {
        let results = SearchEntry.find(query)
        if results.isEmpty {
            VStack(spacing:10) {
                Image(systemName:"magnifyingglass").font(.title2).foregroundColor(.secondary)
                Text(tr("Ничего не найдено","No matching settings")).font(.headline)
                Text(tr("Попробуйте «скорость», PiP или «водяной знак».","Try “speed”, PiP or “watermark”."))
                    .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity).padding(.top,40)
        } else {
            Card {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(results) { hit in
                        if hit.id != results.first?.id { Divider().padding(.leading,34) }
                        let pinned = hit.flag.map { model.config.pinned?.contains($0) == true } ?? false
                        let link = NavigationLink {
                            if hit.key == "pins" { PinSettings() }
                            else { PanelScreen(panel:hit.section,match:hit) }
                        } label: {
                            HStack(spacing:12) {
                                Image(systemName:pinned ? "pin.fill":(hit.key == "pins" ? "pin":hit.section.icon))
                                    .font(.system(size:17,weight:.medium))
                                    .foregroundColor(pinned ? model.config.readableTint:.primary)
                                    .frame(width:22).accessibilityHidden(true)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(hit.flag?.quickLabel ?? hit.label.text).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                    if let hint = prerequisite(hit) {
                                        Text(hit.section.title + " · " + hint).tokFont(13).foregroundColor(TokPalette.detail)
                                            .fixedSize(horizontal:false,vertical:true)
                                    } else if hit.section == .media && hit.key == nil {
                                        Text(tr("Видео без водяного знака","Watermark-free videos"))
                                            .tokFont(13).foregroundColor(TokPalette.detail)
                                            .fixedSize(horizontal:false,vertical:true)
                                    } else if hit.key == "videoButton" {
                                        Text(postMenuHint).tokFont(13).foregroundColor(TokPalette.detail)
                                            .fixedSize(horizontal:false,vertical:true)
                                    } else if hit.key != nil && hit.key != "pins" {
                                        Text(hit.section.title).tokFont(13).foregroundColor(TokPalette.detail)
                                            .fixedSize(horizontal:false,vertical:true)
                                    }
                                }
                                Spacer(minLength:0)
                                if let key = hit.flag, model.config[key], prerequisite(hit) == nil {
                                    Image(systemName:"checkmark").font(.system(size:14,weight:.bold)).foregroundColor(model.config.readableTint)
                                        .accessibilityLabel(tr("Включено","On"))
                                }
                                NextArrow()
                            }.multilineTextAlignment(.leading).foregroundColor(.primary).padding(.vertical,12)
                                .frame(minHeight:53).contentShape(Rectangle())
                        }.buttonStyle(RowPress()).accessibilityIdentifier("JerkTok.result."+hit.id)
                        if let flag = hit.flag, flag.canPin {
                            link.accessibilityHint(pinned ? tr("Закреплено","Pinned"):"")
                                .modifier(PinAction(flag:flag))
                        } else { link }
                    }
                }
            }
        }
    }
}

struct PinSettings: View {
    @ObservedObject var model = Model.shared
    @State private var query = ""
    @FocusState private var focus:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        let pinned = model.config.pinned?.filter(\.canPin) ?? []
        let matches = Set(SearchEntry.find(query).compactMap(\.flag))
        SettingsPage(search:query) {
            SearchLine(placeholder:tr("Найти переключатель","Find a switch"),text:$query,focus:$focus)
            if normal(query).isEmpty {
                Card {
                    SettingValue {
                        Text(tr("Закреплено","Pinned")).tokFont(16,weight:570)
                    } value: {
                        Text("\(pinned.count) / 5").foregroundColor(.secondary).monospacedDigit()
                    }.padding(.vertical,8).frame(minHeight:52)
                    if pinned.isEmpty {
                        Note(tr("Закрепите до пяти настроек на главном экране JerkTok.",
                                "Pin up to five switches to the JerkTok home screen.")).padding(.bottom,12)
                    } else {
                        ForEach(pinned,id:\.self) { flag in
                            Divider()
                            choice(flag,pinned:pinned)
                        }
                    }
                }.animation(reduced ? nil:.easeInOut(duration:0.19),value:pinned)
            } else if !matches.contains(where:\.canPin) { Note(tr("Ничего не найдено","No matching switches")) }
            if pinned.count >= 5 && (normal(query).isEmpty || matches.contains { $0.canPin && !pinned.contains($0) }) {
                Note(tr("Выберите новую настройку, затем укажите, какую заменить.",
                        "Choose a new switch, then pick the pin to replace."))
            }
            ForEach(Panel.allCases,id:\.self) { panel in
                let options = panel.flags.filter { $0.canPin && (normal(query).isEmpty ? !pinned.contains($0):matches.contains($0)) }
                if !options.isEmpty {
                    Card(panel.title) {
                        ForEach(options,id:\.self) { flag in
                            if flag != options.first { Divider() }
                            choice(flag,pinned:pinned)
                        }
                    }
                }
            }
        }.settingsHeader(tr("Быстрый доступ","Quick access"))
    }
    @ViewBuilder private func choice(_ option:Flag,pinned:[Flag]) -> some View {
        let selected = pinned.contains(option)
        let full = !selected && pinned.count >= 5
        let label = HStack(spacing:10) {
            Image(systemName:full ? "arrow.left.arrow.right.circle":(selected ? "minus.circle.fill":"plus.circle"))
                .foregroundColor(selected ? .red:model.config.readableTint).font(.system(size:19))
                .accessibilityHidden(true)
            Text(option.quickLabel).foregroundColor(.primary).multilineTextAlignment(.leading)
                .fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:4)
        }.padding(.vertical,10).frame(minHeight:50).contentShape(Rectangle())
        if full {
            Menu {
                Section(tr("Что заменить?","Which pin should be replaced?")) {
                    PinReplacements(flag:option,pinned:pinned)
                }
            } label: { label }
                .buttonStyle(RowPress())
                .accessibilityHint(tr("Выберите закрепление для замены","Choose a pin to replace"))
        } else {
            HStack(spacing:0) {
                Button { model.changePin(option) } label: { label }.buttonStyle(RowPress())
                    .accessibilityValue(selected ? tr("Закреплено","Pinned"):tr("Не закреплено","Unpinned"))
                    .accessibilityHint(selected ? tr("Открепить","Unpin"):tr("Закрепить","Pin"))
                if selected, pinned.count > 1, let index = pinned.firstIndex(of:option) {
                    Menu {
                        PinMoves(flag:option,pinned:pinned)
                    } label: {
                        Image(systemName:"arrow.up.arrow.down").font(.system(size:16,weight:.medium))
                            .foregroundColor(TokPalette.detail).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(tr("Переместить «\(option.quickLabel)»","Move \(option.quickLabel)"))
                        .accessibilityValue(tr("\(index+1) из \(pinned.count)","\(index+1) of \(pinned.count)"))
                }
            }
        }
    }
}
