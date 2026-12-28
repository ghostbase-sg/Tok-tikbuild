import AVFoundation
import Photos
import UIKit
import ImageIO

private final class MediaRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, MyPost.allowed(url) else { completionHandler(nil); return }
        completionHandler(URLRequest(url:url))
    }
}

enum TransferError: Error { case noPermission, fileExpired, missingTrack, unsupported, photos, noSpace }

/// All I/O and media probing is outside the main actor. No host cookies, account
/// headers, query rewriting, or background tasks survive the export.
enum MediaFiles {
    static func collect(_ files: [MediaSource],into folder: URL,
                        progress: @escaping @MainActor (Int,Int) -> Void) async throws -> [URL] {
        guard !files.isEmpty, files.count <= 100 else { throw JTError.invalid }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 240
        let session = URLSession(configuration:config,delegate:MediaRedirects(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var result: [URL] = []
        var remaining = 1_073_741_824
        for (index,file) in files.enumerated() {
            try Task.checkCancellation()
            await progress(index+1,files.count)
            var found: URL?
            var error: Error = TransferError.fileExpired
            for url in file.mirrors {
                try Task.checkCancellation()
                do {
                    let (tmp,response) = try await session.download(from:url)
                    defer { try? FileManager.default.removeItem(at:tmp) }
                    try Task.checkCancellation()
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                          let final = http.url, MyPost.allowed(final) else { throw TransferError.fileExpired }
                    let (ext,size) = try inspect(tmp,kind:file.kind,limit:remaining)
                    let output = folder.appendingPathComponent(String(format:"TikTok-%03d.%@",index+1,ext))
                    try FileManager.default.moveItem(at:tmp,to:output)
                    try FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:output.path)
                    remaining -= size
                    found = output
                    break
                } catch JTError.tooLarge { throw JTError.tooLarge }
                  catch let reason as CocoaError where reason.code == .fileWriteOutOfSpace { throw TransferError.noSpace }
                  catch let reason {
                    try Task.checkCancellation()
                    if (reason as? URLError)?.code == .notConnectedToInternet { throw reason }
                    error = reason
                }
            }
            guard let found else { throw error }
            result.append(found)
        }
        return result
    }

    static func inspect(_ url: URL,kind: MediaSource.Kind,limit: Int) throws -> (String,Int) {
        let info = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size > 12 else { throw TransferError.unsupported }
        guard size <= limit, kind != .image || size <= 50 * 1024 * 1024 else { throw JTError.tooLarge }
        let f = try FileHandle(forReadingFrom:url)
        defer { try? f.close() }
        let header = [UInt8](try f.read(upToCount:32) ?? Data())
        guard let ext = MediaSource.fileType(header,kind:kind) else { throw TransferError.unsupported }
        if kind == .image {
            guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let data = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                  let w = data[kCGImagePropertyPixelWidth] as? Int, let h = data[kCGImagePropertyPixelHeight] as? Int,
                  w > 0, h > 0, w <= 24000, h <= 24000, w*h <= 100_000_000 else { throw TransferError.unsupported }
        }
        return (ext,size)
    }

    static func render(_ file: URL,size: VideoSize,audio: Bool) async throws -> URL {
        let asset = AVURLAsset(url:file)
        guard try await !asset.load(.hasProtectedContent) else { throw TransferError.unsupported }
        let tracks = try await asset.loadTracks(withMediaType:audio ? .audio:.video)
        guard let track = tracks.first else { throw TransferError.missingTrack }
        if !audio {
            guard size != .source else { return file }
            let dimensions = try await track.load(.naturalSize)
            let ceiling: CGFloat = size == .hd1080 ? 1080:720
            if min(abs(dimensions.width),abs(dimensions.height)) <= ceiling,
               max(abs(dimensions.width),abs(dimensions.height)) <= (size == .hd1080 ? 1920:1280) {
                return file
            }
        }
        let preset = audio ? AVAssetExportPresetAppleM4A :
            (size == .hd1080 ? AVAssetExportPreset1920x1080:AVAssetExportPreset1280x720)
        let type: AVFileType = audio ? .m4a:.mp4
        guard try await asset.load(.isExportable), let session = AVAssetExportSession(asset:asset,presetName:preset),
              session.supportedFileTypes.contains(type) else { throw TransferError.unsupported }
        let output = file.deletingLastPathComponent().appendingPathComponent(audio ? "TikTok-audio.m4a":"TikTok-video.mp4")
        session.outputURL = output
        session.outputFileType = type
        session.shouldOptimizeForNetworkUse = true
        try Task.checkCancellation()
        await withTaskCancellationHandler(operation:{
            await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
                session.exportAsynchronously { done.resume() }
            }
        },onCancel:{ session.cancelExport() })
        try Task.checkCancellation()
        guard session.status == .completed else { throw TransferError.unsupported }
        return output
    }

    static func storeImage(_ data: Data,into folder: URL) async throws -> URL {
        guard let ext = MediaSource.fileType(Array(data.prefix(32)),kind:.image) else { throw TransferError.unsupported }
        let url = folder.appendingPathComponent("TikTok.\(ext)")
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        _ = try inspect(url,kind:.image,limit:50*1024*1024)
        return url
    }
    static func addToPhotos(_ urls: [URL],video: Bool) async throws {
        guard Bundle.main.object(forInfoDictionaryKey:"NSPhotoLibraryAddUsageDescription") != nil else {
            throw TransferError.noPermission
        }
        let status = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard status == .authorized || status == .limited else { throw TransferError.noPermission }
        try Task.checkCancellation()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for file in urls {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with:video ? .video:.photo,fileURL:file,options:nil)
                }
            }
        } catch { throw TransferError.photos }
    }
}

@MainActor
final class Notice: UIView, JTDecoration {
    private let title = UILabel()
    private let wheel = UIActivityIndicatorView(style:.medium)
    fileprivate let cancel = Control(type:.custom)
    private static weak var current: Notice?

    init(in view: UIView,text: String,cancel action: (() -> Void)? = nil) {
        super.init(frame:.zero)
        let host = view.window ?? view
        backgroundColor = UIColor(white:0.105,alpha:0.96)
        layer.cornerRadius = 17
        layer.cornerCurve = .continuous
        layer.shadowOffset = CGSize(width:0,height:3)
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 10
        translatesAutoresizingMaskIntoConstraints = false
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        if let action {
            wheel.color = .white
            wheel.startAnimating()
            row.addArrangedSubview(wheel)
            cancel.setImage(UIImage(systemName:"xmark.circle.fill"),for:.normal)
            cancel.tintColor = .white
            cancel.accessibilityLabel = tr("Отменить","Cancel")
            cancel.addAction(UIAction { _ in action() },for:.touchUpInside)
            cancel.widthAnchor.constraint(equalToConstant:44).isActive = true
            cancel.heightAnchor.constraint(equalToConstant:44).isActive = true
        } else { isUserInteractionEnabled = false }
        title.numberOfLines = 0
        title.font = TypeScale.text(14,weight:550)
        title.textColor = .white
        title.text = text
        title.textAlignment = .center
        row.addArrangedSubview(title)
        if action != nil { row.addArrangedSubview(cancel) }
        addSubview(row)
        host.addSubview(self)
        let safe = host.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo:safe.centerXAnchor),
            bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:action == nil ? -74:-98),
            leadingAnchor.constraint(greaterThanOrEqualTo:safe.leadingAnchor,constant:16),
            widthAnchor.constraint(lessThanOrEqualToConstant:480),
            row.leadingAnchor.constraint(equalTo:leadingAnchor,constant:16),
            row.trailingAnchor.constraint(equalTo:trailingAnchor,constant:action == nil ? -16:-3),
            row.topAnchor.constraint(equalTo:topAnchor,constant:action == nil ? 12:3),
            row.bottomAnchor.constraint(equalTo:bottomAnchor,constant:action == nil ? -12:-3)
        ])
        if !UIAccessibility.isReduceMotionEnabled {
            alpha = 0
            transform = CGAffineTransform(translationX:0,y:8)
            UIView.animate(withDuration:0.2) { self.alpha = 1; self.transform = .identity }
        }
        UIAccessibility.post(notification:.announcement,argument:text)
    }
    required init?(coder: NSCoder) { nil }
    func update(_ text: String) { title.text = text }
    static func show(_ text: String,in view: UIView? = nil) {
        guard let view = view ?? Host.instance.top?.viewIfLoaded else { return }
        current?.removeFromSuperview()
        let note = Notice(in:view,text:text)
        current = note
        DispatchQueue.main.asyncAfter(deadline:.now()+2.6) { [weak note] in
            UIView.animate(withDuration:0.2,animations:{ note?.alpha = 0 },completion:{ _ in note?.removeFromSuperview() })
        }
    }
}

@MainActor
private final class FileExport: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static var current: FileExport?
    let folder: URL
    init(_ folder: URL) { self.folder = folder }
    func finish() {
        try? FileManager.default.removeItem(at:folder)
        if Self.current === self { Self.current = nil }
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,didPickDocumentsAt urls: [URL]) {
        finish()
        if !urls.isEmpty { Notice.show(tr("Файл сохранён","Saved to Files")) }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish() }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish() }
}

@MainActor
enum Transfer {
    private static var task: Task<Void,Never>?
    private static var swept = false
    private static func folder() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sg.ghostbase.jerktok.exports",isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        if !swept {
            swept = true
            for file in (try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] {
                if UUID(uuidString:file.lastPathComponent) != nil { try? fm.removeItem(at:file) }
            }
        }
        let dir = root.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
        return dir
    }
    static func start(_ files: [MediaSource],from view: UIView,size: VideoSize = .source,
                      audio: Bool = false,clean: Bool? = nil,destination: SaveTo? = nil) {
        guard let kind = files.first?.kind, files.allSatisfy({ $0.kind == kind }) else { return }
        let label = clean.map { $0 ? tr("Без водяного знака","No watermark"):tr("Обычная копия","Standard copy") }
        run(from:view,kind:kind,audio:audio,destination:destination,title:label) { folder,note in
            var urls = try await MediaFiles.collect(files,into:folder) { n,count in
                if count > 1 { note.update(tr("Фото \(n) из \(count)","Photo \(n) of \(count)")) }
            }
            if kind == .video, let input = urls.first {
                if audio { note.update(tr("Извлекаем звук","Extracting audio")) }
                else if size != .source { note.update(tr("Готовим видео","Preparing video")) }
                urls = [try await MediaFiles.render(input,size:size,audio:audio)]
            }
            return urls
        }
    }
    static func image(_ image: UIImage,from view: UIView) {
        run(from:view,kind:.image,audio:false,destination:nil,title:nil) { folder,_ in
            guard let pixels = image.cgImage, pixels.width * pixels.height <= 32_000_000 else { throw JTError.tooLarge }
            let bytes = await Task.detached(priority:.userInitiated) { image.pngData() }.value
            guard let bytes else { throw TransferError.unsupported }
            return [try await MediaFiles.storeImage(bytes,into:folder)]
        }
    }
    private static func run(from view: UIView,kind: MediaSource.Kind,audio: Bool,destination: SaveTo?,title: String?,
                            collect: @escaping @MainActor (URL,Notice) async throws -> [URL]) {
        guard task == nil, FileExport.current == nil else {
            Notice.show(tr("Дождитесь окончания сохранения","Finish the current download first"),in:view)
            return
        }
        guard let window = view.window else { return }
        var target = destination ?? Model.shared.config.saveTo ?? .photos
        if (audio || kind == .voice) && target == .photos { target = .files }
        let note = Notice(in:window,text:title ?? tr("Сохраняем…","Saving…"),cancel:{ task?.cancel() })
        task = Task { [weak window] in
            var temporary: URL?
            var handedOff = false
            defer {
                note.removeFromSuperview()
                if !handedOff, let temporary { try? FileManager.default.removeItem(at:temporary) }
                task = nil
            }
            do {
                let folder = try folder()
                temporary = folder
                let urls = try await collect(folder,note)
                try Task.checkCancellation()
                guard let window, !urls.isEmpty else { return }
                if target == .photos {
                    note.update(tr("Добавляем в «Фото»","Adding to Photos"))
                    note.cancel.isHidden = true
                    do {
                        try await MediaFiles.addToPhotos(urls,video:kind == .video)
                        note.removeFromSuperview()
                        Notice.show(tr("Сохранено в «Фото»","Saved to Photos"),in:window)
                        return
                    } catch let error as TransferError {
                        note.removeFromSuperview()
                        guard let vc = Host.instance.top, !(vc is UIAlertController) else { throw error }
                        let title = error == .noPermission ? tr("Нет доступа к «Фото»","Photos access denied") :
                            tr("«Фото» не приняло файл","Photos couldn’t import this format")
                        let alert = UIAlertController(title:title,message:tr("Сохранить в «Файлы» без повторной загрузки?","Save to Files without downloading again?"),preferredStyle:.alert)
                        alert.addAction(UIAlertAction(title:tr("В «Файлы»","Save to Files"),style:.default) { _ in
                            DispatchQueue.main.async {
                                if !deliver(urls,folder:folder,into:.files,window:window) { try? FileManager.default.removeItem(at:folder) }
                            }
                        })
                        alert.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel) { _ in try? FileManager.default.removeItem(at:folder) })
                        handedOff = true
                        vc.present(alert,animated:true)
                        return
                    }
                }
                handedOff = deliver(urls,folder:folder,into:target,window:window)
                if !handedOff { throw JTError.unavailable }
            } catch {
                guard !Task.isCancelled else { return }
                note.removeFromSuperview()
                Notice.show(message(error),in:window)
            }
        }
    }
    private static func deliver(_ files: [URL],folder: URL,into destination: SaveTo,window: UIWindow) -> Bool {
        guard let top = Host.instance.top, top.viewIfLoaded?.window === window, !(top is UIAlertController),
              !top.isBeingDismissed, FileExport.current == nil else { return false }
        if destination == .share {
            return Media.share(files,from:top.view) { try? FileManager.default.removeItem(at:folder) }
        }
        let picker = UIDocumentPickerViewController(forExporting:files,asCopy:true)
        let delegate = FileExport(folder)
        FileExport.current = delegate
        picker.delegate = delegate
        picker.presentationController?.delegate = delegate
        top.present(picker,animated:true)
        return true
    }
    private static func message(_ error: Error) -> String {
        switch error {
        case TransferError.missingTrack: return tr("В файле нет нужной дорожки","This file has no matching track")
        case TransferError.fileExpired: return tr("Ссылка недоступна. Откройте публикацию заново.","Link unavailable. Reopen this post.")
        case TransferError.unsupported: return tr("Формат файла не поддерживается","Unsupported file format")
        case TransferError.noSpace: return tr("На устройстве недостаточно места","Not enough space on this device")
        case JTError.tooLarge: return tr("Файл слишком большой","File is too large")
        case is URLError: return tr("Не удалось загрузить файл. Проверьте соединение.","Download failed. Check your connection.")
        default: return tr("Не удалось сохранить файл","Couldn’t save file")
        }
    }
}
