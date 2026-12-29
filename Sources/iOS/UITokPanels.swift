import SwiftUI

struct FeedSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        SettingsPage {
            Card(tr("Что скрыть","Filter out")) {
                Switches([.ads,.live,.shop])
                Divider()
                SettingLine(.ai,hint:tr("По отметке TikTok или автора.","Based on labels from TikTok or the creator."))
                Divider()
                Switches([.accounts,.reposts])
                Divider()
                ListLink(.exceptions)
                if !model.config[.reposts] {
                    Note(tr("Укажите заранее, чьи репосты оставить. Список действует при включённом фильтре «Репосты».",
                            "Choose whose reposts to keep. This list applies when the Reposts filter is on."))
                        .padding(.bottom,12)
                }
            }
            Card(tr("Мои правила","My rules")) {
                ListLink(.words)
                Divider()
                ListLink(.tags)
                Divider()
                ListLink(.authors)
                Divider()
                ListLink(.alwaysShow)
                Divider()
                SettingLine(.exactWords,hint:tr("«Чай» скроет «чай», но оставит «чайник». Правило действует и в комментариях.",
                                               "“Tea” won’t match “teacher”. Applies to comments too."))
            }
            DurationFilter()
            Card(tr("Действия в ленте","Feed controls")) {
                SettingLine(.filterShortcuts,hint:model.config[.filterShortcuts] ? postMenuHint:
                             tr("Скрывайте авторов и хештеги прямо из ленты.","Hide creators and hashtags from the feed."))
                Divider()
                SettingLine(.holdFiltered,hint:tr("Выберите «Показать один раз» или «Дальше».",
                                                   "Choose Show once or Skip."))
            }
            Card(tr("Жесты","Gestures")) {
                Switches([.noRefresh,.noDouble])
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.22),value:model.config[.reposts])
    }
}

private struct DurationFilter: View {
    @ObservedObject var model = Model.shared
    private let choices = [0,5,10,15,20,30,45,60,90,120,180,300,600,900,1200,1800,2700,3600]
    private var low: Int { model.config.minSeconds ?? 0 }
    private var high: Int { model.config.maxSeconds ?? 0 }
    private var lower: Binding<Int> {
        Binding(get:{ low },set:{ model.config.minSeconds = $0 == 0 ? nil:$0 })
    }
    private var upper: Binding<Int> {
        Binding(get:{ high },set:{ model.config.maxSeconds = $0 == 0 ? nil:$0 })
    }
    var body: some View {
        Card(tr("Длительность видео","Video length")) {
            ChoiceRow(title:tr("От","Minimum"),values:choices.filter { high == 0 || $0 <= high },
                      selection:lower,label:duration)
            Divider()
            ChoiceRow(title:tr("До","Maximum"),values:choices.filter { $0 == 0 || $0 >= low },
                      selection:upper,label:duration)
            if low != 0 || high != 0 {
                Divider()
                Button(tr("Снять ограничения","Remove limits")) {
                    var c = model.config
                    c.minSeconds = nil
                    c.maxSeconds = nil
                    model.config = c
                }.frame(minHeight:49)
            }
        }.indexed("duration")
    }
    private func duration(_ seconds:Int) -> String {
        if seconds == 0 { return tr("Без ограничений","No limit") }
        if seconds < 60 { return tr("\(seconds) с","\(seconds) sec") }
        if seconds % 60 == 0 { return tr("\(seconds/60) мин","\(seconds/60) min") }
        return tr("\(seconds/60) мин \(seconds%60) с","\(seconds/60) min \(seconds%60) sec")
    }
}

struct InboxSettings: View {
    @ObservedObject var model = Model.shared
    @State private var erase = false
    @State private var failed = false
    @Environment(\.accessibilityReduceMotion) var reduced
    private var lockHint: String {
        if ChatLock.any && !model.config[.lockChats] {
            return tr("Ранее закрытые чаты по-прежнему защищены.","Chats you already locked still require Face ID.")
        }
        return tr("В меню чата ••• выберите «Закрыть с Face ID». При выходе чат снова заблокируется.",
                  "Open the chat menu ••• and choose Lock with Face ID. The chat locks again when you leave.")
    }

    var body: some View {
        SettingsPage {
            Card(tr("В чатах","In chats")) {
                SettingLine(.keepText,hint:tr("Хранить текст на устройстве. Новые сообщения могут сохраниться ещё до открытия чата.",
                                              "Save text on this device, including new messages that arrive before you open a chat."))
                if model.config[.keepText] {
                    MessagePreview(seconds:model.config[.exactTime]).padding(.bottom,8)
                    Note(tr("Нажмите «Удалено ›», чтобы прочитать копию. Поиск доступен в меню ••• → «История чата».",
                            "Tap Deleted › to read the saved copy. To search, go to ••• → Chat history.")).padding(.bottom,12)
                }
                Divider()
                SettingLine(.exactTime)
                Divider()
                SettingLine(.voiceNotes,hint:tr("Кнопка рядом с сообщением, если TikTok разрешает загрузку.",
                                               "Show a save button when TikTok allows downloads."))
            }
            Card(tr("Входящие","Inbox")) {
                SettingLine(.markRead,hint:tr("Галочка справа внизу отмечает загруженные чаты после подтверждения. Защищённые чаты пропускаются.",
                                             "Tap the checkmark at the bottom right and confirm to mark loaded chats as read. Locked chats are skipped."))
                Divider()
                SettingLine(.lockChats,hint:lockHint)
                if model.config[.lockChats] {
                    Note(tr("Во «Входящих» по возможности скрываются текст и аватар. Имя и уведомления остаются видны.",
                            "Inbox previews and avatars are hidden where supported. Names and notifications stay visible."))
                        .padding(.bottom,12)
                }
                if ChatLock.any {
                    Note(tr("Для снятия защиты откройте чат с Face ID, нажмите на замок и выберите «Снять блокировку».",
                            "To remove a lock, open the chat with Face ID, tap the padlock and choose Remove lock."))
                        .padding(.bottom,12)
                }
            }
            Card(tr("На этом устройстве","On this device")) {
                DisclosureGroup {
                    VStack(alignment:.leading,spacing:12) {
                        detail("bubble.left",tr("В историю попадает обычный текст, который TikTok показал в чате или доставил во «Входящие». Сохранение не отмечает чат прочитанным.",
                                                "History keeps text shown in a chat or delivered to your TikTok Inbox. Saving a copy doesn’t mark the chat as read."))
                        detail("lock",tr("В защищённых чатах текст сохраняется только после разблокировки. Исчезающие сообщения пропускаются.",
                                         "In locked chats, text is saved only after you unlock the chat. Disappearing messages are skipped."))
                        detail("moon",tr("Если iOS приостановила TikTok или список чатов ещё не загружен, часть сообщений может не сохраниться.",
                                         "Some messages may be missed if iOS suspends TikTok or your inbox hasn’t loaded yet."))
                    }.padding(.bottom,14)
                } label: {
                    Text(tr("Как работает антиудаление","How Anti-Delete works"))
                        .foregroundColor(.primary).fixedSize(horizontal:false,vertical:true)
                        .padding(.vertical,9).frame(minHeight:50)
                }
                Divider()
                Button(role:.destructive) { erase = true } label: {
                    HStack(spacing:11) {
                        Text(tr("Очистить локальную историю","Clear local history"))
                        Spacer()
                    }.foregroundColor(.red).padding(.vertical,10).frame(minHeight:52).contentShape(Rectangle())
                }.buttonStyle(RowPress())
                Note(tr("До 1 500 сообщений. При отключении антиудаления копии остаются на устройстве.",
                        "Up to 1,500 messages. Turning off Anti-Delete keeps existing copies on this device.")).padding(.bottom,12)
            }.indexed("eraseMessages")
        }
        .animation(reduced ? nil:.easeInOut(duration:0.23),value:model.config[.keepText])
        .animation(reduced ? nil:.easeInOut(duration:0.2),value:model.config[.lockChats])
        .confirmationDialog(tr("Удалить сохранённые сообщения всех аккаунтов на этом устройстве?","Delete saved messages for all accounts on this device?"),
                            isPresented:$erase,titleVisibility:.visible) {
            Button(tr("Стереть копии","Clear copies"),role:.destructive) {
                Task {
                    do {
                        try await TextCache.store.erase()
                        Notice.show(tr("История очищена","History cleared"))
                    } catch { failed = true }
                }
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        } message: { Text(tr("Переписка в TikTok останется на месте.","Your TikTok messages will stay intact.")) }
        .alert(tr("Не удалось очистить историю","Could not clear history"),isPresented:$failed) { Button("OK") {} }
    }

    private func detail(_ symbol: String,_ description: String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:10) {
            Image(systemName:symbol).font(.system(size:15)).frame(width:20).accessibilityHidden(true)
            Text(description).tokFont(14).fixedSize(horizontal:false,vertical:true)
        }.foregroundColor(TokPalette.detail).frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct MessagePreview: View {
    let seconds:Bool
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        Button {
            withAnimation(reduced ? nil:.easeInOut(duration:0.2)) { open.toggle() }
        } label: {
            SettingValue {
                HStack(spacing:9) {
                    Image(systemName:"bubble.left.fill").font(.system(size:16)).foregroundColor(.secondary).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:2) {
                        Text(tr("Пример","Example")).tokFont(12).foregroundColor(TokPalette.detail)
                        Text(open ? tr("Встретимся в семь?","Meet at seven?"):tr("Удалено ›","Deleted ›"))
                            .tokFont(15,weight:570).foregroundColor(open ? .primary:.red)
                    }.multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }
            } value: {
                HStack(spacing:9) {
                    if seconds { Text("14:26:09").font(.caption.monospacedDigit()).foregroundColor(.secondary) }
                    Image(systemName:open ? "eye.slash":"eye").font(.system(size:16)).foregroundColor(.secondary).accessibilityHidden(true)
                }
            }
            .padding(.vertical,7).padding(.horizontal,13).frame(minHeight:50)
            .background(Color.secondary.opacity(0.1),in:RoundedRectangle(cornerRadius:13,style:.continuous))
        }
        .buttonStyle(RowPress())
        .accessibilityHint(open ? tr("Скрыть текст примера","Hide the sample text"):
                                tr("Посмотреть пример сохранённого сообщения","Show a sample saved message"))
    }
}

struct ConfirmSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var example = Flag.likeVideo
    @State private var preview = false
    var body: some View {
        let flags = Panel.confirm.flags
        let count = flags.filter { model.config[$0] }.count
        let all = count == flags.count
        SettingsPage {
            Card(tr("Спрашивать перед действием","Ask before")) {
                SettingValue {
                    Text(tr("Выбрано \(count) из \(flags.count)","\(count) of \(flags.count) selected"))
                        .tokFont(14).foregroundColor(TokPalette.detail).monospacedDigit()
                } value: {
                    Button(all ? tr("Снять все","Clear all"):tr("Выбрать все","Select all")) {
                        var c = model.config
                        for f in flags { c[f] = !all }
                        model.config = c
                    }.tokFont(15,weight:580).frame(minWidth:44,minHeight:44)
                        .accessibilityLabel(all ? tr("Отключить все подтверждения","Turn off all confirmations"):
                                                  tr("Включить все подтверждения","Turn on all confirmations"))
                }.padding(.vertical,4)
                Divider()
                Switches(flags)
            }
            Card {
                Menu {
                    ForEach(flags,id:\.self) { action in
                        Button(action.title) {
                            example = action
                            withAnimation(reduced ? nil:.easeOut(duration:0.16)) { preview = true }
                        }
                    }
                } label: {
                    HStack {
                        Text(tr("Пример подтверждения","Preview confirmation"))
                            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Image(systemName:"chevron.up.chevron.down").font(.system(size:12,weight:.semibold))
                            .foregroundColor(TokPalette.detail).accessibilityHidden(true)
                    }.padding(.vertical,8).frame(minHeight:49).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Note(tr("Выберите действие. Пример ничего не отправит.","Choose an action to preview. Nothing will be sent."))
                    .padding(.bottom,12)
            }
        }
        .accessibilityHidden(preview)
        .overlay {
            if preview {
                ConfirmationPanel(flag:example,creator:nil) { _ in
                    withAnimation(reduced ? nil:.easeOut(duration:0.17)) { preview = false }
                }.transition(.opacity)
            }
        }
    }
}
