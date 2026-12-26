import SwiftUI
import LocalAuthentication
import UniformTypeIdentifiers

final class Vault: ObservableObject {
    static let shared = Vault()
    @Published private(set) var data = History()
    @Published private(set) var working = false
    @Published var failure = false
    private var ready = false
    private let queue = DispatchQueue(label:"sg.ghostbase.JerkTok.vault",qos:.userInitiated)

    private static func folder() throws -> URL {
        let base = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,
                                               appropriateFor:nil,create:true)
        var folder = base.appendingPathComponent("sg.ghostbase.JerkTok",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,
                                               attributes:[.protectionKey:FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder.appendingPathComponent("messages-v1.json")
    }

    func load() {
        guard !ready, !working else { return }
        working = true
        queue.async {
            do {
                let file = try Self.folder()
                let result = FileManager.default.fileExists(atPath:file.path)
                    ? try JSONDecoder().decode(History.self,from:Data(contentsOf:file)) : History()
                DispatchQueue.main.async { self.data = result; self.working = false; self.ready = true }
            } catch { DispatchQueue.main.async { self.working = false; self.failure = true } }
        }
    }

    func update(_ change: @escaping (inout History) throws -> Void, done: (() -> Void)? = nil) {
        guard ready, !working else { failure = true; return }
        working = true
        let current = data
        queue.async {
            do {
                var history = current
                try change(&history)
                let file = try Self.folder()
                let data = try JSONEncoder().encode(history)
                guard data.count <= 64 * 1024 * 1024 else { throw JTError.tooLarge }
                try data.write(to:file,options:[.atomic,.completeFileProtection])
                let saved = history
                DispatchQueue.main.async { self.data = saved; self.working = false; done?() }
            } catch { DispatchQueue.main.async { self.failure = true; self.working = false } }
        }
    }

    static func canLock(_ ctx: LAContext) -> Bool {
        guard let reason = Bundle.main.object(forInfoDictionaryKey:"NSFaceIDUsageDescription") as? String,
              !reason.isEmpty else { return false }
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil) && ctx.biometryType == .faceID
    }
    static func auth(_ success: @escaping () -> Void, failure: @escaping () -> Void) {
        let ctx = LAContext()
        guard canLock(ctx) else { failure(); return }
        ctx.localizedFallbackTitle = ""
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                           localizedReason:tr("Доступ к локальному диалогу JerkTok","Open a local JerkTok chat")) { ok,_ in
            DispatchQueue.main.async { if ok { success() } else { failure() } }
        }
    }
}

struct InboxView: View {
    @ObservedObject var vault = Vault.shared
    @State private var importing = false
    @State private var erase = false
    @State private var query = ""
    var body: some View {
        List {
            Section {
                Button { importing = true } label: { Label(tr("Импорт выгрузки TikTok","Import TikTok data"),systemImage:"square.and.arrow.down") }
                if !vault.data.chats.isEmpty {
                    Button(tr("Прочитать все в архиве","Mark local archive as read")) {
                        vault.update { $0.unread.removeAll() }
                    }.disabled(vault.data.unread.isEmpty)
                }
                if vault.working { ProgressView() }
            } footer: {
                Text(tr("Загрузите JSON с историей чатов до 32 МБ из своей выгрузки. Время без часового пояса трактуется как UTC. Face ID защищает просмотр локальной копии. Статус в TikTok не меняется.",
                        "Import chat history from your own TikTok JSON export, up to 32 MB. Dates without a zone use UTC. Face ID gates the local view only. TikTok read status stays unchanged."))
            }
            Section {
                let keys = vault.data.chats.keys.filter { query.isEmpty || normal($0).contains(normal(query)) }
                    .sorted { (vault.data.chats[$0]?.last?.date ?? .distantPast) > (vault.data.chats[$1]?.last?.date ?? .distantPast) }
                ForEach(keys,id:\.self) { key in
                    NavigationLink { ThreadView(key:key) } label: {
                        HStack {
                            if vault.data.unread.contains(key) { Circle().fill(Color.accentColor).frame(width:8,height:8) }
                            Text(key).lineLimit(2)
                            Spacer()
                            if vault.data.locked.contains(key) { Image(systemName:"lock.fill").foregroundColor(.secondary) }
                            else { Text("\(vault.data.chats[key]?.count ?? 0)").foregroundColor(.secondary) }
                        }
                    }
                }
            }
            if !vault.data.chats.isEmpty {
                Button(tr("Стереть локальную историю","Erase local history"),role:.destructive) { erase = true }
            }
        }
        .onAppear { vault.load() }
        .disabled(vault.working)
        .searchable(text:$query,prompt:tr("Диалоги","Chats"))
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            guard case .success(let url) = result else { vault.failure = true; return }
            vault.update { history in
                let incoming = try History.parse(readLocal(url,max:32*1024*1024))
                try history.merge(incoming)
            }
        }
        .confirmationDialog(tr("Стереть все локальные диалоги?","Erase all local chats?"),isPresented:$erase,titleVisibility:.visible) {
            Button(tr("Стереть","Erase"),role:.destructive) { vault.update { $0 = History() } }
        }
        .alert(tr("Архив недоступен","Archive unavailable"),isPresented:$vault.failure) {
            Button("OK") {}
        } message: { Text(tr("Проверьте размер и формат JSON или доступ к хранилищу.","Check the JSON format, file size and device storage.")) }
    }
}

struct ThreadView: View {
    let key: String
    @ObservedObject var vault = Vault.shared
    @State private var opened = false
    @State private var failed = false
    @State private var pending = false
    @State private var query = ""
    @State private var active = true
    var locked: Bool { vault.data.locked.contains(key) }
    var body: some View {
        SwiftUI.Group {
            if active && (!locked || opened) { timeline }
            else {
                VStack(spacing:16) {
                    Image(systemName:"faceid").font(.largeTitle)
                    Button(tr("Открыть с Face ID","Unlock with Face ID")) {
                        pending = true
                        Vault.auth({ pending = false; opened = true; read() },failure:{ pending = false; failed = true })
                    }.disabled(pending)
                }
            }
        }.navigationTitle(key)
            .onAppear { if !locked { read() } }
            .onDisappear { opened = false; query = "" }
            .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in
                active = false; opened = false; query = ""
            }
            .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)) { _ in active = true }
            .alert(tr("Face ID недоступен или проверка отменена","Face ID unavailable or canceled"),isPresented:$failed) { Button("OK") {} }
    }
    var timeline: some View {
        let rows = vault.data.chats[key] ?? []
        let filtered = rows.indices.filter { query.isEmpty || normal(rows[$0].body).contains(normal(query)) }
        return List {
            Section {
                Button {
                    pending = true
                    let wasLocked = locked
                    Vault.auth({
                        vault.update { file in
                            if wasLocked { file.locked.remove(key) } else { file.locked.insert(key) }
                        }
                        opened = false; pending = false
                    },failure:{ pending = false; failed = true })
                } label: {
                    Label(locked ? tr("Снять блокировку","Remove lock"):tr("Защитить с Face ID","Require Face ID"),systemImage:"faceid")
                }.disabled(pending || vault.working)
            } footer: {
                Text(tr("Метка удаления появляется только при явном признаке удаления в файле.","Only explicit deletion flags in the file are shown."))
            }
            ForEach(filtered,id:\.self) { i in
                let item = rows[i]
                VStack(alignment:.leading,spacing:6) {
                    HStack { Text(item.from).font(.subheadline.bold()); Spacer()
                        if item.deleted { Label(tr("Удалено","Deleted"),systemImage:"trash").font(.caption).foregroundColor(.red) }
                    }
                    if !item.body.isEmpty { Text(item.body).textSelection(.enabled) }
                    Text(item.date.formatted(date:.abbreviated,time:.standard)).monospacedDigit().font(.caption).foregroundColor(.secondary)
                }.padding(.vertical,4)
            }
        }.searchable(text:$query,prompt:tr("Сообщения","Messages"))
    }
    private func read() {
        if vault.data.unread.contains(key) { vault.update { $0.unread.remove(key) } }
    }
}
