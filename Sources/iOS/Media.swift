import AVFoundation
import SafariServices
import SwiftUI
import UniformTypeIdentifiers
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
        let dir = folder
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
            else if header.starts(with:[82,73,70,70]), header.count >= 12, String(bytes:header[8..<12],encoding:.ascii) == "WEBP" { ext = "webp" }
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

@MainActor
enum Media {
    private static func source(_ model: NSObject?) -> URL? {
        guard let values = obj(model,"URLList") as? [String] else { return nil }
        return values.compactMap { URL(string:$0) }.first(where:MyPost.allowed)
    }
    private static func permitted(_ post: NSObject) -> Bool {
        guard let policy = obj(post,"videoControl") else { return false }
        return yes(policy,"allowDownload") && number(policy,"preventDownloadType")?.intValue == 0
            && !yes(post,"disableDownload") && !yes(post,"preventDownload") && !yes(post,"isAds") && !yes(post,"isLive")
    }
    static func actions(_ post: NSObject,_ view: UIView) -> [UIMenuElement] {
        let c = Model.shared.config
        var items: [UIMenuElement] = []
        if c[.links], let link = string(post,"shareURL").flatMap(CleanLink.make) {
            items.append(UIAction(title:tr("Копировать чистую ссылку","Copy clean link"),image:UIImage(systemName:"link")) { _ in
                UIPasteboard.general.string = link.absoluteString
            })
            items.append(UIAction(title:tr("Открыть в Safari","Open in Safari"),image:UIImage(systemName:"safari")) { [weak view] _ in
                guard view?.displayed == true else { return }
                Host.instance.top?.present(SFSafariViewController(url:link),animated:true)
            })
        }
        guard c[.saveMedia] || c[.saveAudio] || c[.saveImages], permitted(post) else { return items }
        func save(_ name: String,_ urls:[URL],_ preset: String? = nil) -> UIAction {
            UIAction(title:name,image:UIImage(systemName:"square.and.arrow.down")) { [weak view,weak post] _ in
                guard let view, view.displayed, let post, permitted(post),
                      obj(view.presenter,"model") === post || obj(Host.instance.post,"model") === post else { return }
                export(urls,from:view,preset:preset)
            }
        }
        let video = obj(post,"video")
        if let file = source(obj(video,"downloadURL")) {
            if c[.saveMedia] {
                var options = [save(tr("Исходный файл TikTok","Original TikTok download"),[file])]
                if let other = source(obj(video,"h264DownloadURL")), other != file {
                    options.append(save("H.264",[other]))
                }
                options.append(save(tr("До 1080p","Up to 1080p"),[file],AVAssetExportPreset1920x1080))
                options.append(save(tr("До 720p","Up to 720p"),[file],AVAssetExportPreset1280x720))
                items.append(UIMenu(title:tr("Сохранить видео","Save video"),image:UIImage(systemName:"video"),children:options))
            }
            if c[.saveAudio] { items.append(save(tr("Аудиодорожка M4A","M4A audio track"),[file],AVAssetExportPresetAppleM4A)) }
        }
        if c[.saveImages] {
            if let cover = source(obj(video,"originCover")) { items.append(save(tr("Обложка","Cover"),[cover])) }
            if let avatar = source(obj(obj(post,"author"),"avatarLarger")) { items.append(save(tr("Аватар автора","Creator avatar"),[avatar])) }
            let photos = obj(obj(post,"photoAlbum"),"photos") as? [NSObject] ?? obj(post,"images") as? [NSObject] ?? []
            var choices: [UIMenuElement] = []
            var all: [URL] = []
            for (n,photo) in photos.prefix(50).enumerated() {
                if let file = source(obj(photo,"userWatermarkedPhotoURL")) {
                    all.append(file)
                    choices.append(save(tr("Фото ","Photo ") + String(n+1),[file]))
                }
            }
            if all.count > 1, all.count == photos.count { choices.insert(save(tr("Вся карусель","All photos"),all),at:0) }
            if !choices.isEmpty { items.append(UIMenu(title:tr("Фотографии","Photos"),children:choices)) }
        }
        return items
    }
    private static var exporting: AVAssetExportSession?
    private static var task: Task<Void,Never>?
    private static func export(_ urls:[URL],from view:UIView,preset:String?) {
        guard task == nil else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("JerkTok-\(UUID().uuidString)",isDirectory:true)
        let cancel = Control(type:.custom)
        cancel.setTitle(tr("  Сохранение · Отменить  ","  Saving · Cancel  "),for:.normal)
        cancel.backgroundColor = UIColor.black.withAlphaComponent(0.82)
        cancel.titleLabel?.font = .preferredFont(forTextStyle:.callout)
        cancel.sizeToFit()
        cancel.layer.cornerRadius = 12
        cancel.center = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
        cancel.addAction(UIAction { _ in task?.cancel(); exporting?.cancelExport() },for:.touchUpInside)
        view.addSubview(cancel)
        task = Task { [weak view] in
            var shared = false
            defer {
                cancel.removeFromSuperview()
                if !shared { try? FileManager.default.removeItem(at:dir) }
                task = nil
            }
            do {
                var files = try await OwnDownload.collect(urls,into:dir)
                if let preset, let first = files.first {
                    let asset = AVURLAsset(url:first)
                    guard !asset.hasProtectedContent, asset.isExportable,
                          let session = AVAssetExportSession(asset:asset,presetName:preset) else { throw JTError.unavailable }
                    let audio = preset == AVAssetExportPresetAppleM4A
                    let url = dir.appendingPathComponent(audio ? "Audio.m4a":"Video.mp4")
                    session.outputURL = url
                    session.outputFileType = audio ? .m4a:.mp4
                    try Task.checkCancellation()
                    exporting = session
                    await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
                        session.exportAsynchronously { done.resume() }
                    }
                    exporting = nil
                    guard session.status == .completed else { throw JTError.unavailable }
                    files = [url]
                }
                try Task.checkCancellation()
                guard let view, view.displayed else { return }
                shared = share(files,from:view) { try? FileManager.default.removeItem(at:dir) }
            } catch {
                guard !Task.isCancelled, view?.displayed == true else { return }
                let alert = UIAlertController(title:tr("Сохранение недоступно","Download unavailable"),
                    message:tr("Проверьте соединение и доступность файла в TikTok.","Check your connection and file availability in TikTok."),preferredStyle:.alert)
                alert.addAction(UIAlertAction(title:"OK",style:.cancel))
                Host.instance.top?.present(alert,animated:true)
            }
        }
    }
    @discardableResult
    static func share(_ items:[Any],from view:UIView,completion:(() -> Void)? = nil) -> Bool {
        guard let vc = Host.instance.top, !(vc is UIAlertController), view.displayed else { return false }
        let sheet = UIActivityViewController(activityItems:items,applicationActivities:nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = view.bounds
        sheet.completionWithItemsHandler = { _,_,_,_ in completion?() }
        vc.present(sheet,animated:true)
        return true
    }
}
