import SwiftUI

@MainActor
enum MessageTime {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    static func clock(_ date: Date) -> String { formatter.string(from:date) }
    static func date(_ stamp: Double) -> Date? {
        guard stamp.isFinite, stamp > 0 else { return nil }
        var seconds = stamp
        while seconds >= 1e11 { seconds /= 1000 }
        return Date(timeIntervalSince1970:seconds)
    }
}

struct ChatHistory: View {
    let entries: [MessageBook.Entry]
    let focus: MessageBook.Entry?
    let onClose: () -> Void
    let onClear: () async throws -> Void
    @State private var query = ""
    @State private var onlyDeleted = false
    @State private var confirm = false
    @State private var failed = false
    @State private var focused = true
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let selected = focused ? focus:nil
        let text = normal(query)
        let indices = entries.indices.filter { i in
            (!onlyDeleted || entries[i].recalled) && (text.isEmpty || normal(entries[i].body).contains(text))
        }
        VStack(spacing:0) {
            HStack {
                Button(action:onClose) { Image(systemName:"chevron.left").font(.headline).frame(width:44,height:44) }
                    .accessibilityLabel(tr("Вернуться в диалог","Back to conversation"))
                Spacer()
                Text(tr("История чата","Chat history")).font(Font(TypeScale.text(17,weight:650)))
                Spacer()
                Button(role:.destructive) { confirm = true } label: { Image(systemName:"trash").frame(width:44,height:44) }
                    .accessibilityLabel(tr("Очистить историю этого чата","Clear this chat history"))
            }.padding(.horizontal,6)
            if let selected {
                ScrollView {
                    bubble(selected).padding(.top,30)
                    Button(tr("Показать всю историю","Show all messages")) { focused = false }
                        .font(.subheadline.weight(.semibold)).padding(.top,14)
                }.padding(.horizontal,18)
            } else {
                HStack(spacing:8) {
                    Image(systemName:"magnifyingglass").foregroundColor(.secondary)
                    TextField(tr("Поиск по тексту","Search messages"),text:$query).disableAutocorrection(true)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName:"xmark.circle.fill").foregroundColor(.secondary) }
                            .accessibilityLabel(tr("Очистить поиск","Clear search"))
                    }
                }.padding(11).background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:12))
                    .padding(.horizontal,16).padding(.vertical,10)
                Picker(tr("Сообщения","Messages"),selection:$onlyDeleted) {
                    Text(tr("Все","All")).tag(false)
                    Text(tr("Удалённые","Deleted")).tag(true)
                }.pickerStyle(.segmented).padding(.horizontal,16).padding(.bottom,10)
                if indices.isEmpty {
                    Spacer()
                    Image(systemName:"bubble.left.and.bubble.right").font(.largeTitle).foregroundColor(.secondary)
                    Text(entries.isEmpty ? tr("Показанные сообщения появятся здесь","Viewed messages will appear here"):
                            tr("Нет подходящих сообщений","No matching messages"))
                        .font(.subheadline).foregroundColor(.secondary).padding()
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:15) {
                            ForEach(indices,id:\.self) { i in bubble(entries[i]) }
                        }.padding(16)
                    }
                }
            }
        }
        .background(Color(uiColor:.systemBackground).ignoresSafeArea())
        .tint(Model.shared.config.accent.color)
        .accessibilityAction(.escape) { onClose() }
        .confirmationDialog(tr("Стереть локальные копии этого диалога?","Clear local copies of this chat?"),
                            isPresented:$confirm,titleVisibility:.visible) {
            Button(tr("Стереть","Clear"),role:.destructive) {
                Task {
                    do { try await onClear(); onClose() }
                    catch { failed = true }
                }
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        }
        .alert(tr("Не удалось очистить историю","Couldn’t clear history"),isPresented:$failed) { Button("OK") {} }
    }
    private func bubble(_ entry: MessageBook.Entry) -> some View {
        let own = entry.outgoing == true
        let color = Model.shared.config.accent.color
        return VStack(alignment:own ? .trailing:.leading,spacing:6) {
            HStack(spacing:6) {
                if entry.recalled {
                    Text(tr("Удалено","Deleted")).foregroundColor(.red).fontWeight(.semibold)
                }
                Text(PostDate.format(entry.date.timeIntervalSince1970)).foregroundColor(.secondary).monospacedDigit()
            }.font(.caption)
            Text(entry.body)
                .font(Font(TypeScale.text(16))).multilineTextAlignment(.leading).textSelection(.enabled)
                .padding(.horizontal,14).padding(.vertical,10)
                .background(own ? color.opacity(scheme == .dark ? 0.26:0.11):Color.secondary.opacity(0.12),
                            in:RoundedRectangle(cornerRadius:17,style:.continuous))
        }
        .padding(own ? .leading:.trailing,32)
        .frame(maxWidth:.infinity,alignment:own ? .trailing:.leading)
    }
}
