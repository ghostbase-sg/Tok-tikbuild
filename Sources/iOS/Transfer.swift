import AVFoundation
import Photos
import UIKit
import ImageIO

enum TransferError: Error { case noPermission, fileExpired, missingTrack, unsupported, photos, noSpace, itemChanged }

/// AVAssetExportSession is not Sendable. Keep construction, progress reads,
/// cancellation and the final status check on one actor. The system completion
/// callback only resumes a continuation and never touches the session.
private actor MediaEncoder {
    private let session: AVAssetExportSession
    private var running = false

    init(asset: AVURLAsset,preset: String,type: AVFileType,output: URL) throws {
        guard let session = AVAssetExportSession(asset:asset,presetName:preset),
              session.supportedFileTypes.contains(type) else { throw TransferError.unsupported }
        session.outputURL = output
        session.outputFileType = type
        session.shouldOptimizeForNetworkUse = true
        self.session = session
    }

    func run(_ report: @escaping @MainActor @Sendable (Float) -> Void) async throws {
        try Task.checkCancellation()
        let monitor = Task { await self.observeProgress(report) }
        await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
            guard !Task.isCancelled else { done.resume(); return }
            running = true
            session.exportAsynchronously { done.resume() }
        }
        running = false
        monitor.cancel()
        await monitor.value
        try Task.checkCancellation()
        guard session.status == .completed else { throw TransferError.unsupported }
    }

    private func observeProgress(_ report: @escaping @MainActor @Sendable (Float) -> Void) async {
        while !Task.isCancelled {
            do { try await Task.sleep(nanoseconds:300_000_000) } catch { return }
            guard running else { return }
            if session.status == .exporting {
                let progress = session.progress
                await report(progress)
            }
        }
    }

    func cancel() {
        guard running else { return }
        running = false
        session.cancelExport()
    }
}

/// All I/O and media probing is outside the main actor. No host cookies, account
/// headers, query rewriting, or background tasks survive the export.
enum MediaFiles {
    static let maxImageSize = 50 * 1024 * 1024
    static func collect(_ files: [MediaSource],into folder: URL,
                        progress: @escaping @MainActor @Sendable (Int,Int,Int64,Int64) -> Void) async throws -> [URL] {
        guard !files.isEmpty, files.count <= 100 else { throw JTError.invalid }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 240
        // A nil delegate queue guarantees serial delivery. Per-task delegates
        // validate redirects, limit transfer size and report actual progress.
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        var result: [URL] = []
        var remaining = 1_073_741_824
        for (index,file) in files.enumerated() {
            try Task.checkCancellation()
            await progress(index+1,files.count,0,0)
            var found: URL?
            var error: Error = TransferError.fileExpired
            for url in file.mirrors {
                try Task.checkCancellation()
                do {
                    let request = MediaDownload(folder:folder,index:index,kind:file.kind,limit:remaining) { bytes,expected in
                        progress(index+1,files.count,bytes,expected)
                    }
                    let output = try await request.start(url,in:session)
                    try Task.checkCancellation()
                    remaining -= output.bytes
                    found = output.url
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
        guard size <= limit, kind != .image || size <= maxImageSize else { throw JTError.tooLarge }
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

    static func render(_ file: URL,size: VideoSize,audio: Bool,
                       progress: @escaping @MainActor @Sendable (Float) -> Void) async throws -> URL {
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
        guard try await asset.load(.isExportable) else { throw TransferError.unsupported }
        let output = file.deletingLastPathComponent().appendingPathComponent(audio ? "TikTok-audio.m4a":"TikTok-video.mp4")
        let encoder = try MediaEncoder(asset:asset,preset:preset,type:type,output:output)
        try await withTaskCancellationHandler(operation:{
            try await encoder.run(progress)
        },onCancel:{
            Task { await encoder.cancel() }
        })
        return output
    }

    static func storeImage(_ data: Data,into folder: URL) async throws -> URL {
        guard let ext = MediaSource.fileType(Array(data.prefix(32)),kind:.image) else { throw TransferError.unsupported }
        let url = folder.appendingPathComponent("TikTok.\(ext)")
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        _ = try inspect(url,kind:.image,limit:maxImageSize)
        return url
    }
    // Keep an exported carousel in order in Files and avoid repeatedly
    // offering to replace "TikTok-001.mp4". No author or post IDs in names.
    static func nameExports(_ urls: [URL]) async throws -> [URL] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let prefix = "TikTok-"+formatter.string(from:Date())
        return try urls.enumerated().map { index,url in
            try Task.checkCancellation()
            let suffix = urls.count > 1 ? String(format:"-%03d",index+1):""
            let renamed = url.deletingLastPathComponent().appendingPathComponent(prefix+suffix)
                .appendingPathExtension(url.pathExtension)
            try FileManager.default.moveItem(at:url,to:renamed)
            return renamed
        }
    }
    static func addToPhotos(_ urls: [URL],video: Bool,stillCurrent: Media.Validity?) async throws {
        guard Bundle.main.object(forInfoDictionaryKey:"NSPhotoLibraryAddUsageDescription") != nil else {
            throw TransferError.noPermission
        }
        let status = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        // The permission callback can arrive while iOS still covers our scene.
        // Only commit once we can check the visible item again.
        guard await Transfer.foreground() else { throw CancellationError() }
        if let stillCurrent, !(await stillCurrent()) { throw TransferError.itemChanged }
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
    private let progress = UIProgressView(progressViewStyle:.bar)
    fileprivate let cancel = Control(type:.custom)
    private static weak var current: Notice?
    fileprivate static weak var activeTransfer: Notice?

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
            Self.activeTransfer = self
            wheel.color = .white
            wheel.startAnimating()
            row.addArrangedSubview(wheel)
            cancel.setImage(UIImage(systemName:"xmark.circle.fill"),for:.normal)
            cancel.tintColor = .white
            cancel.accessibilityLabel = tr("Отменить","Cancel")
            cancel.addAction(UIAction { [weak self] _ in
                self?.cancel.isEnabled = false
                self?.update(tr("Отменяем…","Cancelling…"))
                action()
            },for:.touchUpInside)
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
        let avoidTransfer = Self.activeTransfer?.superview === host
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo:safe.centerXAnchor),
            bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:action != nil ? -98:(avoidTransfer ? -164:-74)),
            leadingAnchor.constraint(greaterThanOrEqualTo:safe.leadingAnchor,constant:16),
            widthAnchor.constraint(lessThanOrEqualToConstant:480),
            row.leadingAnchor.constraint(equalTo:leadingAnchor,constant:16),
            row.trailingAnchor.constraint(equalTo:trailingAnchor,constant:action == nil ? -16:-3),
            row.topAnchor.constraint(equalTo:topAnchor,constant:action == nil ? 12:3),
            row.bottomAnchor.constraint(equalTo:bottomAnchor,constant:action == nil ? -12:-3)
        ])
        if action != nil {
            progress.translatesAutoresizingMaskIntoConstraints = false
            progress.trackTintColor = UIColor.white.withAlphaComponent(0.18)
            progress.progressTintColor = UIColor(Model.shared.config.tint)
            progress.isHidden = true
            addSubview(progress)
            NSLayoutConstraint.activate([
                progress.leadingAnchor.constraint(equalTo:leadingAnchor,constant:17),
                progress.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-17),
                progress.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-3),
                progress.heightAnchor.constraint(equalToConstant:2)
            ])
        }
        if !UIAccessibility.isReduceMotionEnabled {
            alpha = 0
            transform = CGAffineTransform(translationX:0,y:8)
            UIView.animate(withDuration:0.2) { self.alpha = 1; self.transform = .identity }
        }
        UIAccessibility.post(notification:.announcement,argument:text)
    }
    required init?(coder: NSCoder) { nil }
    func update(_ text: String,fraction: Float? = nil) {
        guard superview != nil else { return }
        if title.text != text { title.text = text }
        guard let fraction, fraction.isFinite, cancel.isEnabled else { progress.isHidden = true; return }
        let value = min(1,max(0,fraction))
        let animate = !UIAccessibility.isReduceMotionEnabled && !progress.isHidden && progress.progress < value
        progress.isHidden = false
        progress.setProgress(value,animated:animate)
    }
    static func show(_ text: String,in view: UIView? = nil) {
        show(text,in:view,transferResult:false)
    }
    fileprivate static func show(_ text: String,in view: UIView?,transferResult: Bool) {
        guard let view = view ?? Host.instance.top?.viewIfLoaded else { return }
        current?.removeFromSuperview()
        let note = Notice(in:view,text:text)
        current = note
        DispatchQueue.main.asyncAfter(deadline:.now()+2.6) { [weak note] in
            guard let note, note.superview != nil else { return }
            if transferResult, UIApplication.shared.applicationState != .active {
                // The app resigned active just after displaying this result.
                Transfer.report(text,in:note.window)
                note.removeFromSuperview()
                return
            }
            UIView.animate(withDuration:0.2,animations:{ note.alpha = 0 },completion:{ _ in note.removeFromSuperview() })
        }
    }
}

@MainActor
private final class FileExport: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private static var retained: FileExport?
    static var active: Bool {
        guard let retained else { return false }
        if retained.picker == nil { retained.finish(); return false }
        return true
    }
    private weak var picker: UIDocumentPickerViewController?
    private weak var window: UIWindow?
    let folder: URL
    init(_ folder: URL,picker: UIDocumentPickerViewController,window: UIWindow) {
        self.folder = folder
        self.picker = picker
        self.window = window
        super.init()
        Self.retained = self
    }
    func finish(_ message: String? = nil) {
        guard Self.retained === self else { return }
        try? FileManager.default.removeItem(at:folder)
        Self.retained = nil
        if let message { Transfer.report(message,in:window) }
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,didPickDocumentsAt urls: [URL]) {
        finish(urls.isEmpty ? tr("«Файлы» не подтвердили сохранение","Files didn’t confirm the save"):tr("Сохранено в «Файлы»","Saved to Files"))
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(Transfer.cancelled) }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish(Transfer.cancelled) }
}

@MainActor
enum Transfer {
    private static var task: Task<Void,Never>?
    private static weak var fallback: UIAlertController?
    private static var swept = false
    fileprivate static var cancelled: String { tr("Сохранение отменено","Save cancelled") }

    // Let an existing transfer finish if iOS allows it, but never start an
    // authorization prompt, expire a presentation timeout or lose a result
    // behind another app. No polling, background mode or extra execution time.
    fileprivate static func foreground() async -> Bool {
        guard !Task.isCancelled else { return false }
        if UIApplication.shared.applicationState != .active {
            let events = NotificationCenter.default.notifications(named:UIApplication.didBecomeActiveNotification)
            for await _ in events.map({ _ in () }) {
                if UIApplication.shared.applicationState == .active { break }
            }
        }
        return !Task.isCancelled
    }
    static func report(_ message: String,in window: UIWindow?) {
        Task { @MainActor [weak window] in
            guard await foreground() else { return }
            let visible = window.flatMap { !$0.isHidden && $0.windowScene?.activationState != .background ? $0:nil }
            Notice.show(message,in:visible,transferResult:true)
        }
    }

    // A stalled connection has no progress callbacks. Use the feed's existing
    // reuse notifications to recheck the original post even in that case.
    private static weak var source: UIView?
    private static var validate: (() -> Void)?
    static func postWillChange(_ view: UIView) {
        guard source === view, let validate else { return }
        Task { @MainActor in
            guard await foreground() else { return }
            validate()
        }
    }
    private static func mayUpdate(_ note: Notice,_ stillCurrent: Media.Validity?) -> Bool {
        guard Notice.activeTransfer === note, task != nil, note.cancel.isEnabled, !note.cancel.isHidden,
              UIApplication.shared.applicationState == .active else { return false }
        let window = note.window
        guard window != nil, stillCurrent?() != false else {
            // Cancel this transfer while bytes or video frames are still
            // arriving. A recycled post must not unexpectedly open a picker.
            note.cancel.isEnabled = false
            note.removeFromSuperview()
            task?.cancel()
            report(message(TransferError.itemChanged),in:window)
            return false
        }
        return true
    }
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
                      audio: Bool = false,clean: Bool? = nil,destination: SaveTo? = nil,
                      stillCurrent: Media.Validity? = nil) {
        guard let kind = files.first?.kind, files.allSatisfy({ $0.kind == kind }) else { return }
        let copy = clean.map { $0 ? tr("Без водяного знака","No watermark"):tr("Обычная копия","Standard copy") }
        let label = audio ? tr("Загрузка видео","Downloading video"):copy ?? tr("Сохраняем…","Saving…")
        run(from:view,kind:kind,audio:audio,destination:destination,title:label,stillCurrent:stillCurrent) { folder,note in
            var urls = try await MediaFiles.collect(files,into:folder) { n,count,bytes,expected in
                guard mayUpdate(note,stillCurrent) else { return }
                let part = expected > 0 ? min(1,max(0,Float(bytes)/Float(expected))):0
                if count > 1 {
                    note.update(tr("Фото \(n) из \(count)","Photo \(n) of \(count)"),fraction:(Float(n-1)+part)/Float(count))
                } else if expected > 0 {
                    note.update(label + " · \(Int(part*100))%",fraction:part)
                } else if bytes > 0 {
                    let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
                    note.update(label + " · " + bytes.formatted(.byteCount(style:.file).locale(locale)))
                }
            }
            guard await foreground() else { throw CancellationError() }
            guard stillCurrent?() != false else { throw TransferError.itemChanged }
            if kind == .video, let input = urls.first {
                let phase = audio ? tr("Извлекаем звук","Extracting audio"):tr("Готовим видео","Preparing video")
                if audio || size != .source { note.update(phase) }
                urls = [try await MediaFiles.render(input,size:size,audio:audio) { progress in
                    guard mayUpdate(note,stillCurrent), progress.isFinite, (0...1).contains(progress) else { return }
                    note.update(phase+" · \(Int(progress*100))%",fraction:progress)
                }]
            }
            return urls
        }
    }
    static func image(_ image: UIImage,from view: UIView,stillCurrent: Media.Validity? = nil) {
        run(from:view,kind:.image,audio:false,destination:nil,title:nil,stillCurrent:stillCurrent) { folder,_ in
            guard let pixels = image.cgImage, pixels.width * pixels.height <= 32_000_000 else { throw JTError.tooLarge }
            let bytes = await Task.detached(priority:.userInitiated) { image.pngData() }.value
            guard let bytes else { throw TransferError.unsupported }
            return [try await MediaFiles.storeImage(bytes,into:folder)]
        }
    }
    private static func run(from view: UIView,kind: MediaSource.Kind,audio: Bool,destination: SaveTo?,title: String?,
                            stillCurrent: Media.Validity? = nil,
                            collect: @escaping @MainActor (URL,Notice) async throws -> [URL]) {
        guard task == nil, !FileExport.active, fallback?.presentingViewController == nil,
              Media.sharing?.presentingViewController == nil else {
            Notice.show(tr("Дождитесь окончания сохранения","Finish the current download first"),in:view)
            return
        }
        guard let window = view.window else {
            report(message(TransferError.itemChanged),in:nil)
            return
        }
        var target = destination ?? Model.shared.config.saveTo ?? .photos
        if (audio || kind == .voice) && target == .photos { target = .files }
        let note = Notice(in:window,text:title ?? tr("Сохраняем…","Saving…"),cancel:{ task?.cancel() })
        if let stillCurrent {
            source = view
            validate = { [weak note] in
                if let note { _ = mayUpdate(note,stillCurrent) }
            }
        }
        task = Task { [weak window] in
            var temporary: URL?
            var handedOff = false
            defer {
                source = nil
                validate = nil
                note.removeFromSuperview()
                if !handedOff, let temporary { try? FileManager.default.removeItem(at:temporary) }
                task = nil
            }
            do {
                guard stillCurrent?() != false else { throw TransferError.itemChanged }
                let folder = try folder()
                temporary = folder
                let prepared = try await collect(folder,note)
                guard await foreground() else { throw CancellationError() }
                let urls = try await MediaFiles.nameExports(prepared)
                guard await foreground() else { throw CancellationError() }
                guard let window else { throw TransferError.itemChanged }
                guard !urls.isEmpty else { throw TransferError.unsupported }
                guard stillCurrent?() != false else { throw TransferError.itemChanged }
                if target == .photos {
                    note.update(tr("Добавляем в «Фото»","Adding to Photos"))
                    note.cancel.isHidden = true
                    do {
                        try await MediaFiles.addToPhotos(urls,video:kind == .video,stillCurrent:stillCurrent)
                        note.removeFromSuperview()
                        report(tr("Сохранено в «Фото»","Saved to Photos"),in:window)
                        return
                    } catch let error as TransferError {
                        note.removeFromSuperview()
                        guard error == .noPermission || error == .photos else { throw error }
                        guard let vc = await presenter(in:window,saving:true) else { throw error }
                        guard stillCurrent?() != false else { throw TransferError.itemChanged }
                        let title = error == .noPermission ? tr("Нет доступа к «Фото»","Photos access denied") :
                            tr("Не удалось добавить файл в «Фото»","Photos couldn’t import the file")
                        let alert = UIAlertController(title:title,message:tr("Сохранить в «Файлы» без повторной загрузки?","Save to Files without downloading again?"),preferredStyle:.alert)
                        alert.addAction(UIAlertAction(title:tr("В «Файлы»","Save to Files"),style:.default) { _ in
                            guard task == nil else {
                                try? FileManager.default.removeItem(at:folder)
                                report(tr("Сохранение уже выполняется","A save is already in progress"),in:window)
                                return
                            }
                            task = Task { @MainActor in
                                defer { task = nil }
                                if !(await deliver(urls,folder:folder,into:.files,window:window,stillCurrent:stillCurrent)) {
                                    try? FileManager.default.removeItem(at:folder)
                                    let failure: Error = stillCurrent?() == false ? TransferError.itemChanged:JTError.unavailable
                                    report(message(failure),in:window)
                                }
                            }
                        })
                        alert.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel) { _ in
                            try? FileManager.default.removeItem(at:folder)
                            report(cancelled,in:window)
                        })
                        vc.present(alert,animated:true)
                        guard alert.presentingViewController != nil else { throw error }
                        fallback = alert
                        handedOff = true
                        return
                    }
                }
                handedOff = await deliver(urls,folder:folder,into:target,window:window,stillCurrent:stillCurrent)
                if !handedOff && stillCurrent?() == false { throw TransferError.itemChanged }
                if !handedOff { throw JTError.unavailable }
            } catch {
                // A stale post already removed the HUD and announced why.
                if Task.isCancelled && note.superview == nil { return }
                note.removeFromSuperview()
                report(Task.isCancelled ? cancelled:message(error),in:window)
            }
        }
    }
    static func presenter(in window: UIWindow,saving: Bool = false) async -> UIViewController? {
        // A permission sheet or the fallback alert may still be dismissing
        // when its callback runs. Wait for a real presentation opportunity.
        for _ in 0..<18 {
            if saving, !(await foreground()) { return nil }
            guard !Task.isCancelled, !FileExport.active, !window.isHidden else { return nil }
            if let vc = Host.instance.top, vc.viewIfLoaded?.window === window, vc.presentedViewController == nil,
               !vc.isBeingDismissed, !vc.isBeingPresented, vc.transitionCoordinator == nil,
               !(vc is UIAlertController || vc is UIActivityViewController || vc is UIDocumentPickerViewController) {
                return vc
            }
            do { try await Task.sleep(nanoseconds:100_000_000) } catch { return nil }
        }
        return nil
    }
    private static func deliver(_ files: [URL],folder: URL,into destination: SaveTo,window: UIWindow,
                                stillCurrent: Media.Validity?) async -> Bool {
        guard let top = await presenter(in:window,saving:true), !Task.isCancelled, stillCurrent?() != false else { return false }
        if destination == .share {
            return Media.share(files,from:top.view) { try? FileManager.default.removeItem(at:folder) }
        }
        let picker = UIDocumentPickerViewController(forExporting:files,asCopy:true)
        let delegate = FileExport(folder,picker:picker,window:window)
        picker.delegate = delegate
        top.present(picker,animated:true)
        guard picker.presentingViewController != nil else { delegate.finish(); return false }
        picker.presentationController?.delegate = delegate
        return true
    }
    private static func message(_ error: Error) -> String {
        switch error {
        case TransferError.missingTrack: return tr("В файле нет нужной дорожки","This file has no matching track")
        case TransferError.fileExpired: return tr("Ссылка недоступна. Откройте публикацию заново.","Link unavailable. Reopen this post.")
        case TransferError.unsupported: return tr("Формат файла не поддерживается","Unsupported file format")
        case TransferError.noSpace: return tr("На устройстве недостаточно места","Not enough space on this device")
        case TransferError.noPermission: return tr("Нет доступа к «Фото»","Photos access denied")
        case TransferError.photos: return tr("Не удалось добавить файл в «Фото»","Photos couldn’t import the file")
        case TransferError.itemChanged: return tr("На экране уже другой материал. Сохранение отменено.","The item changed. Save cancelled.")
        case JTError.unavailable: return tr("Не удалось открыть окно сохранения","Couldn’t open the export sheet")
        case JTError.tooLarge: return tr("Файл слишком большой","File is too large")
        case is URLError: return tr("Не удалось загрузить файл. Проверьте соединение.","Download failed. Check your connection.")
        default: return tr("Не удалось сохранить файл","Couldn’t save file")
        }
    }
}
