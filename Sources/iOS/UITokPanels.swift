import SwiftUI

struct FeedSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        SettingsPage {
            Card(tr("Пропуск по категориям","Skip by category")) {
                SettingLine(.ads,symbol:"megaphone")
                Divider().padding(.leading,34)
                SettingLine(.live,symbol:"dot.radiowaves.left.and.right")
                Divider().padding(.leading,34)
                SettingLine(.shop,symbol:"bag")
                Divider().padding(.leading,34)
                SettingLine(.ai,symbol:"sparkles",hint:tr("По метке TikTok или автора.","Based on a label from TikTok or the creator."))
                Divider().padding(.leading,34)
                SettingLine(.accounts,symbol:"person.2")
                Divider().padding(.leading,34)
                SettingLine(.reposts,symbol:"arrow.2.squarepath")
                if model.config[.reposts] {
                    Divider().padding(.leading,34)
                    ListLink(.exceptions,title:tr("Исключения","Allow reposts by")).padding(.leading,34)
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
                SettingLine(.exactWords,hint:tr("С фильтром «чай» слово «чайник» останется в ленте и комментариях.",
                                               "Filtering “tea” keeps “teacher” visible in the feed and comments."))
            }
            DurationFilter()
            Card(tr("Действия в ленте","Feed controls")) {
                SettingLine(.filterShortcuts,symbol:"line.3.horizontal.decrease.circle",
                            hint:tr("Скрывайте автора и хештеги из меню ролика.","Hide a creator or hashtags from the video menu."))
                Divider().padding(.leading,34)
                SettingLine(.holdFiltered,symbol:"eye.slash",
                            hint:tr("Нажмите «Показать», чтобы посмотреть скрытую публикацию, или «Дальше» для пропуска.",
                                    "Tap Show post to reveal a filtered post or Skip to move on."))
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
            ChoiceRow(title:tr("Не короче","At least"),values:choices.filter { high == 0 || $0 <= high },
                      selection:lower,label:duration)
            Divider()
            ChoiceRow(title:tr("Не длиннее","At most"),values:choices.filter { $0 == 0 || $0 >= low },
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
        if seconds == 0 { return tr("Без ограничения","Any length") }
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
    var body: some View {
        SettingsPage {
            Card(tr("История чата","Chat history")) {
                SettingLine(.keepText,symbol:"clock.arrow.circlepath",
                            hint:tr("Хранить на устройстве текст уже показанных сообщений.",
                                    "Keep a local copy of messages you’ve already seen."))
                if model.config[.keepText] {
                    MessagePreview().padding(.bottom,12)
                    Note(tr("Нажмите «Удалено», чтобы открыть текст. В меню чата доступна история с поиском.",
                            "Tap Deleted to read the text. Search the history from the chat menu.")).padding(.bottom,12)
                }
                Divider()
                SettingLine(.exactTime,symbol:"clock",hint:tr("Показывать время каждого сообщения в формате 14:26:09.",
                                                              "Show a timestamp like 14:26:09 beside each message."))
                Divider()
                SettingLine(.voiceNotes,symbol:"waveform",hint:tr("Кнопка появится рядом с сообщением, если TikTok разрешает его сохранить.",
                                                                  "Show a save button when TikTok allows voice downloads."))
            }
            Card(tr("Защита чатов","Chat privacy")) {
                SettingLine(.lockChats,symbol:"faceid",hint:tr("Выберите «Закрыть с Face ID» в меню нужного чата.",
                                                             "Choose Lock with Face ID in the menu of each chat you want to protect."))
            }
            Note(tr("При выходе из чата или приложения блокировка включается снова. В поддерживаемых строках списка скрыты фото и текст сообщения. Имя и системные уведомления остаются видимыми.",
                    "Leaving the chat or app locks it again. In supported inbox rows the avatar and message preview are hidden. Names and system notifications stay visible."))
            Card(tr("Входящие","Inbox")) {
                SettingLine(.markRead,symbol:"checkmark.circle",
                            hint:tr("После подтверждения отмечает загруженные чаты как прочитанные. Защищённые чаты пропускает.",
                                    "Ask before marking loaded chats as read. Locked chats are skipped."))
            }
            Card {
                Button(role:.destructive) { erase = true } label: {
                    HStack(spacing:11) {
                        Image(systemName:"trash")
                        Text(tr("Очистить локальную историю","Clear local history"))
                        Spacer()
                    }.foregroundColor(.red).padding(.vertical,10).frame(minHeight:52).contentShape(Rectangle())
                }.buttonStyle(RowPress())
            }.indexed("eraseMessages")
            Note(tr("До 1 500 текстовых сообщений на устройстве. Исчезающие сообщения не сохраняются.",
                    "Up to 1,500 text messages on this device. Disappearing messages are never saved."))
        }
        .animation(reduced ? nil:.easeInOut(duration:0.23),value:model.config[.keepText])
        .confirmationDialog(tr("Стереть копии всех диалогов с этого устройства?","Clear all local conversations on this device?"),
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
}

private struct MessagePreview: View {
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        Button {
            withAnimation(reduced ? nil:.easeInOut(duration:0.2)) { open.toggle() }
        } label: {
            SettingValue {
                HStack(spacing:9) {
                    Image(systemName:"bubble.left.fill").font(.system(size:16)).foregroundColor(.secondary)
                    Text(open ? tr("Встретимся в семь?","Meet at seven?"):tr("Удалено","Deleted"))
                        .font(.subheadline.weight(.medium)).foregroundColor(open ? .primary:.red)
                        .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }
            } value: {
                HStack(spacing:9) {
                    Text("14:26:09").font(.caption.monospacedDigit()).foregroundColor(.secondary)
                    Image(systemName:open ? "eye.slash":"eye").font(.system(size:16)).foregroundColor(.secondary)
                }
            }
            .padding(.vertical,7).padding(.horizontal,13).frame(minHeight:50)
            .background(Color.secondary.opacity(0.1),in:RoundedRectangle(cornerRadius:13,style:.continuous))
        }
        .buttonStyle(RowPress()).accessibilityHint(tr("Пример отображения удалённого сообщения","Preview of a deleted message"))
    }
}

struct ConfirmSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var example = Flag.likeVideo
    @State private var preview = false
    var body: some View {
        let flags = Panel.confirm.flags
        let all = flags.allSatisfy { model.config[$0] }
        SettingsPage {
            Card {
                SettingValue {
                    HStack(spacing:12) {
                        Image(systemName:"checkmark.shield").font(.system(size:22)).foregroundColor(model.config.readableTint).frame(width:26)
                        VStack(alignment:.leading,spacing:4) {
                            Text(tr("Спросить перед действием","Ask before acting")).font(Font(TypeScale.text(16,weight:600)))
                            let count = flags.filter { model.config[$0] }.count
                            Text(tr("Выбрано \(count) из \(flags.count)","\(count) of \(flags.count) selected"))
                                .font(.footnote).foregroundColor(.secondary).monospacedDigit()
                        }
                    }
                } value: {
                    Button(all ? tr("Снять все","Clear all"):tr("Все","Select all")) {
                        var c = model.config
                        for f in flags { c[f] = !all }
                        model.config = c
                    }.font(.subheadline.weight(.semibold)).frame(minWidth:44,minHeight:44)
                        .accessibilityLabel(all ? tr("Отключить все подтверждения","Turn off all confirmations"):
                                                  tr("Включить все подтверждения","Turn on all confirmations"))
                }.padding(.vertical,14)
            }
            Card(tr("Реакции","Reactions")) { Switches([.likeVideo,.likeComment,.favorite,.repost]) }
            Card(tr("Подписки и отправка","Following and sharing")) { Switches([.follow,.unfollow,.comment,.send]) }
            Card(tr("Предпросмотр","Preview")) {
                ChoiceRow(title:tr("Действие","Action"),values:flags,selection:$example,label:{ $0.title })
                Divider()
                Button { withAnimation(reduced ? nil:.easeOut(duration:0.16)) { preview = true } } label: {
                    Label(tr("Показать окно","Preview confirmation"),systemImage:"rectangle.on.rectangle")
                        .frame(minHeight:51)
                }
            }
            Note(tr("Предпросмотр ничего не отправляет. На видео и в комментариях запрос появится перед добавлением лайка.",
                    "The preview won’t send anything. For likes, the prompt appears before adding a like."))
        }
        .overlay {
            if preview {
                ConfirmationPanel(flag:example,creator:nil) { _ in
                    withAnimation(reduced ? nil:.easeOut(duration:0.17)) { preview = false }
                }.transition(.opacity)
            }
        }
    }
}
