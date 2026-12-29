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
    @State private var found: [Int] = []
    @State private var completedQuery = ""
    @State private var measured: CGFloat = 110
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        SwiftUI.Group {
            if focused, let focus {
                preview(focus)
            } else {
                history
                    .background(Color(uiColor:.systemBackground).ignoresSafeArea())
                    .transition(.opacity)
            }
        }
        .tint(Model.shared.config.readableTint)
        .environment(\.locale,Locale(identifier:Model.shared.ru ? "ru":"en"))
        .accessibilityAction(.escape) { onClose() }
        .confirmationDialog(tr("Очистить всю историю этого чата на устройстве?","Clear this chat’s entire history on this device?"),
                            isPresented:$confirm,titleVisibility:.visible) {
            Button(tr("Очистить всю историю чата","Clear entire chat history"),role:.destructive) {
                Task {
                    do { try await onClear(); onClose() }
                    catch { failed = true }
                }
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        } message: {
            Text(tr("Удалятся все сохранённые копии, включая сообщения вне выбранного фильтра. Переписка в TikTok останется.",
                    "This removes all saved copies, including those outside the current filter. Your TikTok messages stay intact."))
        }
        .alert(tr("Не удалось очистить историю","Couldn’t clear history"),isPresented:$failed) { Button("OK") {} }
    }

    private func preview(_ entry: MessageBook.Entry) -> some View {
        GeometryReader { geo in
            ZStack(alignment:.bottom) {
                Color.black.opacity(0.44).ignoresSafeArea().onTapGesture(perform:onClose).accessibilityHidden(true)
                VStack(spacing:8) {
                    HStack {
                        Image(systemName:"clock.arrow.circlepath").foregroundColor(.secondary)
                        Text(tr("Сохранённая копия","Saved copy"))
                            .tokFont(17,weight:650).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button(action:onClose) {
                            Image(systemName:"xmark.circle.fill").font(.title2).foregroundColor(.secondary)
                                .frame(width:44,height:44)
                        }.accessibilityLabel(tr("Закрыть","Close"))
                    }
                    ScrollView {
                        bubble(entry).padding(.vertical,6)
                            .background(GeometryReader { proxy in
                                Color.clear
                                    .onAppear { measured = proxy.size.height }
                                    .onChange(of:proxy.size.height) { measured = $0 }
                            })
                    }
                    .frame(height:min(geo.size.height*0.5,max(60,measured)))
                    Button {
                        withAnimation(reduceMotion ? nil:.easeInOut(duration:0.18)) { focused = false }
                    } label: {
                        Text(tr("Вся история чата","View chat history"))
                            .tokFont(16,weight:600).foregroundColor(.primary)
                            .frame(maxWidth:.infinity,minHeight:48)
                            .background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top,5)
                }
                .padding(.horizontal,18).padding(.top,6).padding(.bottom,16)
                .frame(maxWidth:510)
                .background(Color(uiColor:.systemBackground),in:RoundedRectangle(cornerRadius:22,style:.continuous))
                .padding(12)
                .accessibilityIdentifier("JerkTok.deletedMessagePreview")
            }
        }
    }

    private var history: some View {
        let text = normal(query)
        let candidates = text.isEmpty ? Array(entries.indices):found
        let indices = onlyDeleted ? candidates.filter { entries[$0].recalled }:candidates
        return VStack(spacing:0) {
            HStack {
                Button(action:onClose) { Image(systemName:"chevron.left").font(.headline).frame(width:44,height:44) }
                    .foregroundColor(.primary).accessibilityLabel(tr("Вернуться в диалог","Back to conversation"))
                Spacer()
                Text(tr("История чата","Chat history")).tokFont(17,weight:650)
                    .accessibilityAddTraits(.isHeader).multilineTextAlignment(.center).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Spacer()
                Button(role:.destructive) { confirm = true } label: { Image(systemName:"trash").frame(width:44,height:44) }
                    .disabled(entries.isEmpty).accessibilityLabel(tr("Очистить историю этого чата","Clear this chat history"))
            }.padding(.horizontal,6)
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass").foregroundColor(.secondary)
                TextField(tr("Поиск по тексту","Search messages"),text:$query).disableAutocorrection(true)
                    .textInputAutocapitalization(.never).submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName:"xmark.circle.fill").foregroundColor(.secondary)
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }
                        .accessibilityLabel(tr("Очистить поиск","Clear search"))
                }
            }.padding(.leading,11).padding(.trailing,query.isEmpty ? 11:0).frame(minHeight:44)
                .background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:12))
                .padding(.horizontal,16).padding(.vertical,10)
            Picker(tr("Сообщения","Messages"),selection:$onlyDeleted) {
                Text(tr("Все","All")).tag(false)
                Text(tr("Удалённые","Deleted")).tag(true)
            }.pickerStyle(.segmented).padding(.horizontal,16).padding(.bottom,10)
            if !text.isEmpty && completedQuery != text {
                Spacer()
                ProgressView()
                Spacer()
            } else if indices.isEmpty {
                Spacer()
                Image(systemName:"bubble.left.and.bubble.right").font(.largeTitle).foregroundColor(.secondary)
                Text(entries.isEmpty ? tr("Сохранённые сообщения появятся здесь","Saved messages will appear here"):
                        tr("Нет подходящих сообщений","No matching messages"))
                    .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:15) {
                        ForEach(indices,id:\.self) { i in bubble(entries[i]) }
                    }.padding(16)
                }
            }
        }
        .task(id:text) {
            guard !text.isEmpty, text != completedQuery else { return }
            do { try await Task.sleep(nanoseconds:150_000_000) } catch { return }
            let results = await HistorySearch.find(text,in:entries)
            guard !Task.isCancelled else { return }
            found = results
            completedQuery = text
        }
    }
    private func bubble(_ entry: MessageBook.Entry) -> some View {
        let own = entry.outgoing == true
        let color = Model.shared.config.tint
        return VStack(alignment:own ? .trailing:.leading,spacing:6) {
            HStack(spacing:6) {
                if entry.recalled {
                    Text(tr("Удалено","Deleted")).foregroundColor(.red).fontWeight(.semibold)
                }
                Text(PostDate.format(entry.date.timeIntervalSince1970)).foregroundColor(.secondary).monospacedDigit()
            }.font(.caption)
            Text(entry.body)
                .tokFont(16).multilineTextAlignment(.leading).textSelection(.enabled)
                .padding(.horizontal,14).padding(.vertical,10)
                .background(own ? color.opacity(scheme == .dark ? 0.26:0.11):Color.secondary.opacity(0.12),
                            in:RoundedRectangle(cornerRadius:17,style:.continuous))
        }
        .padding(own ? .leading:.trailing,32)
        .frame(maxWidth:.infinity,alignment:own ? .trailing:.leading)
    }
}

private enum HistorySearch {
    static func find(_ text: String,in entries: [MessageBook.Entry]) async -> [Int] {
        var result: [Int] = []
        for (index,entry) in entries.enumerated() {
            if Task.isCancelled { return [] }
            if normal(entry.body).contains(text) { result.append(index) }
        }
        return result
    }
}
