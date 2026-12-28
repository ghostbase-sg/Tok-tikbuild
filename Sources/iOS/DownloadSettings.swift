import SwiftUI

struct ChoiceRow<T: Hashable>: View {
    let title: String
    let values: [T]
    let selection: Binding<T>
    let label: (T) -> String
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        Menu {
            ForEach(values,id:\.self) { value in
                Button { selection.wrappedValue = value } label: {
                    if value == selection.wrappedValue { Label(label(value),systemImage:"checkmark") }
                    else { Text(label(value)) }
                }
            }
        } label: {
            SettingValue {
                Text(title).foregroundColor(.primary).multilineTextAlignment(.leading).layoutPriority(1)
            } value: {
                HStack(spacing:8) {
                    Text(label(selection.wrappedValue)).font(.subheadline)
                        .foregroundColor(TokPalette.detail).multilineTextAlignment(size.isAccessibilitySize ? .leading:.trailing)
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:12,weight:.semibold)).foregroundColor(.secondary)
                }
            }.fixedSize(horizontal:false,vertical:true).padding(.vertical,10).frame(minHeight:52).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

extension Model {
    func preference<T>(_ path: WritableKeyPath<Settings,T?>,_ fallback: T) -> Binding<T> {
        Binding(get:{ self.config[keyPath:path] ?? fallback },set:{ self.config[keyPath:path] = $0 })
    }
    func enableCleanVideoShortcut() {
        var updated = config
        updated[.saveMedia] = true
        updated[.quickSave] = true
        updated.videoCopy = .clean
        config = updated
    }
}

extension Settings {
    var downloadsVisualMedia:Bool { self[.saveMedia] || self[.saveImages] }
    var audioOnly:Bool { self[.saveAudio] && !downloadsVisualMedia }
    var downloadDestination:SaveTo {
        let requested = saveTo ?? .photos
        return audioOnly && requested == .photos ? .files:requested
    }
}

extension VideoBackup {
    var title:String {
        switch self {
        case .ask: return tr("Спрашивать","Ask each time")
        case .automatic: return tr("Автоматически","Automatic")
        case .never: return tr("Только TikTok","TikTok only")
        }
    }
}

private struct VideoBackupOptions: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var confirmAutomatic = false
    @State private var expanded = false

    // Choosing Automatic must not grant permission before the user has read
    // the disclosure. Dismissing or cancelling keeps the previous choice.
    private var selection:Binding<VideoBackup> {
        Binding(get:{ model.videoBackup },set:{ choice in
            guard choice != model.videoBackup else { return }
            if choice == .automatic { confirmAutomatic = true }
            else { model.videoBackup = choice }
        })
    }
    private var behavior:String {
        switch model.videoBackup {
        case .ask:
            return tr("Если в TikTok нет копии без знака или её не удалось скачать, JerkTok спросит, отправить ли ссылку в DrummerDuck.",
                      "If TikTok’s watermark-free copy is missing or fails to download, JerkTok asks before sending the link to DrummerDuck.")
        case .automatic:
            return tr("Если в TikTok нет копии без знака или её не удалось скачать, JerkTok автоматически отправит ссылку в DrummerDuck.",
                      "If TikTok’s watermark-free copy is missing or fails to download, JerkTok sends the link to DrummerDuck automatically.")
        case .never:
            return tr("Загрузка только из TikTok. JerkTok не отправляет ссылки в DrummerDuck.",
                      "Downloads come only from TikTok. JerkTok sends no links to DrummerDuck.")
        }
    }
    private var privacy:String {
        tr("Только для публичных видео с разрешённым скачиванием. DrummerDuck видит ваш IP-адрес и получает ссылку без параметров. Данные вашего аккаунта не передаются.",
           "Only public videos with downloads enabled qualify. DrummerDuck sees your IP address and receives the link without query parameters. JerkTok shares no account data.")
    }
    var body: some View {
        Card(tr("Резервная загрузка видео","Video download fallback")) {
            ChoiceRow(title:"DrummerDuck",values:VideoBackup.allCases,selection:selection,label:{ $0.title })
                .accessibilityIdentifier("JerkTok.download.videoBackup")
            Note(behavior).padding(.bottom,12)
            if model.videoBackup == .automatic { Note(privacy).padding(.bottom,12) }
            Divider()
            Button {
                withAnimation(reduced ? nil:.easeInOut(duration:0.20)) { expanded.toggle() }
            } label: {
                HStack(spacing:10) {
                    Image(systemName:"info.circle").font(.system(size:16,weight:.medium)).accessibilityHidden(true)
                    Text(tr("Данные и лимиты","Privacy and limits")).font(.subheadline.weight(.medium))
                        .fixedSize(horizontal:false,vertical:true).multilineTextAlignment(.leading)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.down").font(.system(size:12,weight:.semibold))
                        .rotationEffect(.degrees(expanded ? 180:0)).accessibilityHidden(true)
                }.foregroundColor(model.config.readableTint)
                    .padding(.vertical,8).frame(minHeight:47).contentShape(Rectangle())
            }.buttonStyle(RowPress())
                .accessibilityValue(expanded ? tr("Развёрнуто","Expanded"):tr("Свёрнуто","Collapsed"))
                .accessibilityIdentifier("JerkTok.download.videoBackup.details")
            if expanded {
                VStack(alignment:.leading,spacing:9) {
                    if model.videoBackup != .automatic { Note(privacy) }
                    Note(tr("Работает для пункта «Без водяного знака» и быстрой загрузки лучшей копии или копии без знака. Фото, аудио и обычные копии загружаются напрямую.",
                            "Applies to No watermark and to one-tap saves using Best available or No watermark only. Photos, audio and standard copies come directly from TikTok."))
                    Note(tr("Файл до 1 ГиБ. Лимиты DrummerDuck — до 30 запросов в час и 100 в сутки на IP. Доступность и отсутствие знака не гарантированы.",
                            "Files up to 1 GiB. DrummerDuck lists up to 30 requests per hour and 100 per day per IP. Availability and watermark-free results aren’t guaranteed."))
                    Note(tr("Этот выбор хранится только на устройстве.","This choice stays on this device."))
                }.padding(.bottom,13).transition(.opacity)
            }
        }
        .indexed("videoBackup")
        .alert(tr("Разрешить автоматические запросы в DrummerDuck?","Allow automatic requests to DrummerDuck?"),
               isPresented:$confirmAutomatic) {
            Button(tr("Разрешить","Allow")) { model.videoBackup = .automatic }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        } message: {
            let reason = tr("Если TikTok не предоставит копию без знака или загрузка не удастся, JerkTok отправит ссылку без дополнительного запроса.",
                            "If TikTok’s watermark-free copy is missing or fails to download, JerkTok will send the link without asking again.")
            Text(reason + "\n\n" + privacy)
        }
    }
}

struct PostButtonPreview: View {
    @ObservedObject private var model = Model.shared
    var position: Double?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var open = false
    var body: some View {
        let c = model.config
        let left = c[.toolsOnLeft]
        let side: Alignment = left ? .leading:.trailing
        ZStack(alignment:side) {
            TwilightPreview()
            Color.black.opacity(0.13)
            Capsule().fill(.white.opacity(0.8)).frame(width:84,height:4).frame(maxWidth:.infinity).offset(y:67)
            if !open {
                HStack(spacing:5) {
                    if !left { Text(tr("Попробуйте","Try it")); Image(systemName:"arrow.right") }
                    else { Image(systemName:"arrow.left"); Text(tr("Попробуйте","Try it")) }
                }.font(.footnote.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal,10).padding(.vertical,6)
                    .background(.black.opacity(0.46),in:Capsule())
                    .padding(.horizontal,70).offset(y:CGFloat(position ?? c.toolPosition ?? 0)*80-40)
            } else {
                VStack(alignment:.leading,spacing:9) {
                    if c.hasMedia {
                        let quick = c.downloadsVisualMedia && c[.quickSave]
                        Label(quick ? tr("В одно касание","One-tap save"):tr("Меню загрузок","Downloads menu"),
                              systemImage:quick ? "bolt":"list.bullet")
                        Label(c.downloadDestination.title,systemImage:c.downloadDestination.icon)
                    } else {
                        Label(tr("Настройки JerkTok","JerkTok settings"),systemImage:"slider.horizontal.3")
                    }
                }.font(.footnote.weight(.medium)).padding(12)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:13,style:.continuous))
                    .padding(.horizontal,68).transition(.opacity.combined(with:.scale(scale:0.96)))
            }
            Button { open.toggle() } label: {
                Image(systemName:open ? "xmark":(c.hasMedia ? "arrow.down.to.line":"ellipsis"))
                    .font(.system(size:18,weight:.semibold)).foregroundColor(.white)
                    .frame(width:44,height:44).background(.black.opacity(0.47),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.20),lineWidth:0.5))
            }
            .accessibilityLabel(tr("Предпросмотр кнопки на видео","Preview video button"))
            .accessibilityHint(tr("Открывает пример. Файлы не сохраняются.","Opens a preview without saving a file."))
            .padding(.horizontal,12).offset(y:CGFloat(position ?? c.toolPosition ?? 0)*80-40)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height:156).clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
        .animation(reduceMotion ? nil:.spring(response:0.34,dampingFraction:0.86),value:left)
        .animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:open)
    }
}

struct DownloadSettings: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var size
    @Environment(\.settingsTarget) private var target
    @State private var draft: Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            if !c.hasMedia || (c.audioOnly && target == "videoShortcut") {
                quickSetup
            }
            Card(tr("В меню публикации","In the post menu")) {
                SettingLine(.saveMedia,symbol:"video",hint:tr("Пункт «Без водяного знака» доступен, если автор и TikTok разрешают такую копию.",
                                                            "Choose No watermark when the creator and TikTok allow that copy."))
                Divider().padding(.leading,34)
                SettingLine(.saveImages,symbol:"photo.on.rectangle",hint:tr("Один снимок или вся карусель. В комментариях откройте ••• для фото и стикеров.","Choose one photo or the full carousel. Tap ••• on a comment to save a photo or sticker."))
                Divider().padding(.leading,34)
                SettingLine(.saveAudio,symbol:"waveform",hint:tr("Сохранять звук из видео в M4A, когда это разрешено.","Save the audio as M4A when the video allows it."))
            }
            if !c.hasMedia {
                Note(c.hasPostMenu
                    ? tr("При включении загрузок вместо кнопки ••• в ленте появится стрелка. Прежние действия останутся в меню.",
                         "When you enable downloads, the arrow replaces ••• in the feed. Your other actions stay in the menu.")
                    : tr("Включите любой вид загрузки, чтобы на публикациях появилась кнопка со стрелкой.",
                         "Enable a download type to show the download arrow on posts."))
            }
            if c.downloadsVisualMedia {
                Card(c[.saveMedia] ? tr("Копия для загрузки","Download preference"):
                     tr("Копия фото","Photo download preference")) {
                    VStack(spacing:0) {
                        ForEach(VideoCopy.allCases,id:\.self) { choice in
                            if choice != .best { Divider().padding(.leading,32) }
                            copyRow(choice).indexed(choice == .clean ? "videoCopy":
                                (choice == .best ? "videoBest":"videoStandard"))
                        }
                        Note(copyHint).padding(.bottom,12)
                    }
                    if c[.saveMedia] {
                        Divider()
                        ChoiceRow(title:tr("Качество видео","Video quality"),values:VideoSize.allCases,
                                  selection:model.preference(\.videoSize,.source),label:{ $0.title }).indexed("videoQuality")
                    }
                    Divider()
                    SettingLine(.quickSave,symbol:"bolt",hint:quickHint)
                }
            }
            if c[.saveMedia] { VideoBackupOptions() }
            if c.hasMedia {
                Card(tr("Куда сохранять","Save to")) {
                    let options = SaveTo.allCases.filter { !c.audioOnly || $0 != .photos }
                    let columns = Array(repeating:GridItem(.flexible(),spacing:6),count:size.isAccessibilitySize ? 1:options.count)
                    LazyVGrid(columns:columns,spacing:6) {
                        ForEach(options,id:\.self) { place in destination(place) }
                    }.padding(.vertical,10)
                    if c[.saveAudio] && (c.saveTo ?? .photos) == .photos {
                        Note(tr("Аудио откроется в «Файлах».","Audio opens in Files.")).padding(.bottom,12)
                    }
                }.indexed("saveTo")
            }
            if c.hasPostMenu {
                Card(tr("Кнопка на видео","Video button")) {
                    PostButtonPreview(position:draft).padding(.top,13).indexed("videoButton")
                    SettingLine(.toolsOnLeft)
                    Divider()
                    ValueSlider(title:tr("Отступ сверху","Distance from top"),value:model.preference(\.toolPosition,0),
                                range:0...1,step:0.05,label:{ "\(Int(($0*100).rounded()))%" },preview:{ draft = $0 })
                }
            }
        }.animation(reduceMotion ? nil:.easeInOut(duration:0.23),value:c.enabled)
    }
    private var quickSetup:some View {
        Card {
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:10) {
                    Image(systemName:"arrow.down.circle.fill").font(.system(size:22,weight:.medium))
                        .foregroundColor(model.config.readableTint).accessibilityHidden(true)
                    Text(tr("Видео без водяного знака","Watermark-free videos"))
                        .tokFont(17,weight:650).fixedSize(horizontal:false,vertical:true)
                        .accessibilityAddTraits(.isHeader)
                }
                Note(tr("Нажмите на стрелку в ленте, чтобы запросить разрешённую копию без знака. Удерживайте стрелку для других вариантов.",
                        "Tap the arrow in the feed to request a permitted watermark-free copy. Touch and hold for other options."))
                if model.videoBackup == .automatic {
                    Note(tr("Если TikTok не предоставит файл, JerkTok автоматически обратится к DrummerDuck.",
                            "If TikTok can’t provide a copy, JerkTok will automatically ask DrummerDuck."))
                }
                Button {
                    model.enableCleanVideoShortcut()
                    UIAccessibility.post(notification:.announcement,
                        argument:tr("Включена загрузка видео без водяного знака одним нажатием.",
                                    "One-tap saving for watermark-free videos is on."))
                } label: {
                    Text(tr("Включить быструю загрузку","Enable one-tap save"))
                        .tokFont(15,weight:620).multilineTextAlignment(.center)
                        .foregroundColor(model.config.contrastOnTint)
                        .padding(.horizontal,10).padding(.vertical,9)
                        .frame(maxWidth:.infinity,minHeight:46)
                        .background(model.config.tint,in:RoundedRectangle(cornerRadius:11,style:.continuous))
                }
                .buttonStyle(RowPress())
                .accessibilityLabel(tr("Включить загрузку видео без водяного знака одним нажатием",
                                       "Enable one-tap saving for watermark-free videos"))
                .accessibilityIdentifier("JerkTok.download.quickSetup")
            }.padding(.vertical,13).indexed("videoShortcut")
        }
    }
    private func copyRow(_ choice:VideoCopy) -> some View {
        let selected = choice == (model.config.videoCopy ?? .best)
        return Button { model.config.videoCopy = choice } label: {
            HStack(spacing:11) {
                Image(systemName:selected ? "checkmark.circle.fill":"circle")
                    .font(.system(size:19,weight:.medium))
                    .foregroundColor(selected ? model.config.readableTint:Color.secondary.opacity(0.6))
                    .frame(width:21)
                Text(choice.title).foregroundColor(.primary).multilineTextAlignment(.leading)
                Spacer(minLength:4)
            }.padding(.vertical,10).frame(minHeight:51).contentShape(Rectangle())
        }.buttonStyle(RowPress())
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier("JerkTok.download."+choice.rawValue)
    }
    private var copyHint: String {
        let config = model.config
        switch (config.videoCopy ?? .best,config[.quickSave]) {
        case (.best,true): return tr("Одно нажатие сохранит копию без знака, если она доступна. Иначе сохранится обычная копия TikTok.",
                                     "One tap saves a watermark-free copy when available. Otherwise it saves the standard TikTok file.")
        case (.best,false): return tr("Копия без знака будет первой в меню, если она доступна. Вы выбираете файл перед загрузкой.",
                                      "The menu lists a watermark-free copy first when available. You choose the file before saving.")
        case (.clean,true): return tr("Одно нажатие сохранит только копию без знака. Обычный файл можно выбрать вручную в меню.",
                                      "One tap saves only a watermark-free copy. You can choose a standard file manually in the menu.")
        case (.clean,false): return tr("Выберите «Без водяного знака» в меню. Для автоматического выбора включите сохранение одним нажатием.",
                                       "Choose No watermark in the menu. Turn on one-tap save to use this option automatically.")
        case (.standard,true): return tr("Одно нажатие сохранит обычную копию TikTok. На ней может быть водяной знак.",
                                         "One tap saves TikTok’s standard file, which may have a watermark.")
        case (.standard,false): return tr("Первой в меню идёт обычная копия TikTok. На ней может быть водяной знак.",
                                          "The menu lists TikTok’s standard copy first. It may have a watermark.")
        }
    }
    private var quickHint:String {
        let c = model.config
        if !c[.quickSave] {
            return tr("Сейчас нажатие на стрелку в ленте открывает меню загрузки.",
                      "Tapping the arrow in the feed currently opens the download menu.")
        }
        if c[.saveMedia] && c[.saveImages] {
            return tr("Коснитесь стрелки для загрузки ролика или всей карусели. Удерживайте для меню.",
                      "Tap the arrow to save a video or full carousel. Touch and hold for the menu.")
        }
        if c[.saveImages] {
            return tr("Одно нажатие сохранит всю карусель. Для отдельного фото удерживайте стрелку.",
                      "One tap saves the full carousel. Touch and hold the arrow to choose a single photo.")
        }
        return tr("Коснитесь стрелки на видео для загрузки. Удерживайте её для меню.",
                  "Tap the arrow on a video to save it. Touch and hold for the menu.")
    }
    private func destination(_ place: SaveTo) -> some View {
        let selected = model.config.downloadDestination == place
        let tint = model.config.tint
        return Button { model.config.saveTo = place } label: {
            VStack(spacing:7) {
                Image(systemName:place.icon).font(.system(size:20,weight:.medium))
                Text(place.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:69)
                .foregroundColor(selected ? model.config.contrastOnTint:.primary)
                .background(selected ? tint:Color.secondary.opacity(0.07),
                            in:RoundedRectangle(cornerRadius:11,style:.continuous))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
