import SwiftUI
import UniformTypeIdentifiers

// Accept only explicit, individual downloads from the user's own export.
private final class MediaRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, MyPost.allowed(url) else { completionHandler(nil); return }
        completionHandler(URLRequest(url:url))
    }
}

private enum OwnDownload {
    static func collect(_ urls: [URL], into folder: URL) async throws -> [URL] {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration:config,delegate:MediaRedirects(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var result: [URL] = []
        let dir = folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        for (index,url) in urls.enumerated() {
            try Task.checkCancellation()
            guard MyPost.allowed(url) else { throw JTError.invalid }
            let (tmp,response) = try await session.download(from:url)
            defer { try? FileManager.default.removeItem(at:tmp) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let final = http.url, MyPost.allowed(final) else { throw JTError.unavailable }
            let info = try tmp.resourceValues(forKeys:[.fileSizeKey])
            guard let size = info.fileSize, size > 12, size <= 1024*1024*1024 else { throw JTError.tooLarge }
            let f = try FileHandle(forReadingFrom:tmp)
            defer { try? f.close() }
            let header = [UInt8](try f.read(upToCount:16) ?? Data())
            let ext: String
            if header.starts(with:[0xff,0xd8,0xff]) { ext = "jpg" }
            else if header.starts(with:[137,80,78,71,13,10,26,10]) { ext = "png" }
            else if header.count >= 12, String(bytes:header[4..<8],encoding:.ascii) == "ftyp",
                    response.mimeType == "video/mp4" || response.mimeType == "application/octet-stream" { ext = "mp4" }
            else { throw JTError.unavailable }
            let output = dir.appendingPathComponent(String(format:"post-%03d.%@",index+1,ext))
            try FileManager.default.moveItem(at:tmp,to:output)
            try FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:output.path)
            result.append(output)
        }
        return result
    }
}

struct PostList: View {
    @ObservedObject var workspace: MediaWorkspace
    @Environment(\.dismiss) var dismiss
    @State private var browse = false
    @State private var error = false
    @State private var importing = false
    @State private var query = ""
    @State private var posts: [MyPost] = []
    @State private var proposed: [URL] = []
    @State private var transfer: Task<Void,Never>?
    var body: some View {
        List {
            Section {
                Button(tr("Открыть файл JSON","Open JSON file")) { browse = true }
                    .disabled(importing || transfer != nil)
                if importing { ProgressView() }
                if let transfer {
                    HStack { ProgressView(); Spacer()
                        Button(tr("Отмена","Cancel")) { transfer.cancel() }
                    }
                }
            } footer: {
                Text(tr("Выберите раздел публикаций из собственной выгрузки TikTok. Время, место и лайки берутся из файла. Ссылки могут истечь. Загрузка начинается только после подтверждения.",
                        "Choose posts from your own TikTok data export. Time, location and likes come from the file. Links can expire. Downloads need confirmation."))
            }
            ForEach(posts.filter { query.isEmpty || normal($0.title).contains(normal(query)) || $0.timestamp.contains(query) }) { post in
                VStack(alignment:.leading,spacing:9) {
                    if !post.title.isEmpty { Text(post.title).font(.headline).lineLimit(4) }
                    Text(post.timestamp).monospacedDigit().font(.subheadline)
                    if !post.likes.isEmpty { Label(post.likes,systemImage:"heart") }
                    if !post.location.isEmpty { Label(post.location,systemImage:"mappin") }
                    if !post.country.isEmpty { Label(post.country,systemImage:"flag") }
                    if !post.assets.isEmpty {
                        Button { proposed = post.assets } label: {
                            Label(tr("В медиатеку JerkTok","Load into JerkTok") + " · \(post.assets.count)",systemImage:"arrow.down.circle")
                        }.buttonStyle(.borderless).disabled(transfer != nil)
                    }
                }.padding(.vertical,5)
            }
        }
        .searchable(text:$query,prompt:tr("Дата или название","Date or title"))
        .navigationTitle(tr("Мои публикации","My posts"))
        .fileImporter(isPresented:$browse,allowedContentTypes:[.json]) { result in
            importing = true
            DispatchQueue.global(qos:.userInitiated).async {
                do {
                    let loaded = try MyPost.parse(readLocal(result.get(),max:32*1024*1024))
                    DispatchQueue.main.async { posts = loaded; importing = false }
                } catch { DispatchQueue.main.async { importing = false; self.error = true } }
            }
        }
        .confirmationDialog(tr("Загрузить свои материалы с TikTok?","Download your media from TikTok?"),
                            isPresented:Binding(get:{ !proposed.isEmpty },set:{ if !$0 { proposed = [] } }),
                            titleVisibility:.visible,presenting:proposed) { urls in
            Button(tr("Загрузить","Download") + " · \(urls.count)") { load(urls) }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        } message: { urls in Text(Set(urls.compactMap(\.host)).sorted().joined(separator:", ")) }
        .alert(tr("Не удалось открыть данные","Unable to open data"),isPresented:$error) { Button("OK") {} }
        message: { Text(tr("Проверьте раздел Posts в JSON, доступность ссылки и тип файла. Поддерживаются прямые ссылки на MP4, JPG и PNG.",
                           "Check the Posts section, link availability and media type. Only direct MP4, JPG and PNG links are accepted.")) }
        .onDisappear { transfer?.cancel() }
    }
    func load(_ urls:[URL]) {
        guard !urls.isEmpty, transfer == nil else { return }
        transfer = Task { @MainActor in
            defer { transfer = nil }
            do {
                let files = try await OwnDownload.collect(urls,into:workspace.folder)
                try Task.checkCancellation()
                workspace.files = files
                dismiss()
            } catch { if !Task.isCancelled { self.error = true } }
        }
    }
}
