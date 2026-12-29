import AVFoundation
import CryptoKit
import Photos
import UIKit
import ImageIO

enum TransferError: Error {
    case noPermission, fileExpired, missingTrack, unsupported, photos, noSpace, itemChanged
    case denied, limited, timedOut, processing, durationMismatch, missingAudio, ordinaryCopy
}

// Keep the verified playback dimensions with the file. The menu describes
// the preferred rendition, but the first compatible one can be smaller.
private struct PreparedMedia: Sendable {
    let url: URL
    let dimensions: CGSize?
    init(_ url: URL,_ dimensions: CGSize? = nil) {
        self.url = url
        self.dimensions = dimensions
    }

    var detail: String {
        guard let dimensions, (1...65536).contains(dimensions.width), (1...65536).contains(dimensions.height) else { return "" }
        return " · \(Int(dimensions.width.rounded()))×\(Int(dimensions.height.rounded()))"
    }
}

// Each candidate is a rendition, not another file to save. Keep transfers
// serial and share the byte/time limits even when a server sends broken data.
private actor VideoAttempts {
    typealias Check = @MainActor @Sendable () async throws -> Void
    typealias Progress = @MainActor @Sendable (Int64,Int64) -> Void
    enum Export: Sendable {
        case video(VideoSize,excluding: VideoExclusions)
        case audio

        var directExclusions: VideoExclusions? {
            if case let .video(_,excluded) = self { return excluded }
            return nil
        }
    }
    private let folder: URL
    private let export: Export
    private var bytes = 1_073_741_824
    private var seconds: TimeInterval = 180
    private var tried = Set<URL>()

    init(folder: URL,export: Export) {
        self.folder = folder
        self.export = export
    }

    static func retryable(_ error: Error) -> Bool {
        // Only failures specific to a mirror or encoding are retryable.
        // Access, protection, storage and offline errors are final.
        switch error {
        case TransferError.fileExpired,TransferError.missingTrack,TransferError.unsupported,
             TransferError.durationMismatch,TransferError.missingAudio,TransferError.ordinaryCopy:
            return true
        case let e as URLError:
            return [.timedOut,.networkConnectionLost,.cannotFindHost,.cannotConnectToHost,.dnsLookupFailed,
                    .badServerResponse,.cannotParseResponse,.zeroByteResource,.httpTooManyRedirects,
                    .cannotDecodeContentData,.cannotDecodeRawData].contains(e.code)
        case let e as AVError:
            return [.fileFormatNotRecognized,.fileFailedToParse,.invalidSourceMedia,.noSourceTrack,
                    .decodeFailed,.decoderNotFound,.operationNotSupportedForAsset].contains(e.code)
        default: return false
        }
    }
    private func checkBudget() throws {
        try Task.checkCancellation()
        guard bytes > 12 else { throw JTError.tooLarge }
        guard seconds >= 1 else { throw TransferError.timedOut }
    }

    private func fetch(_ url: URL,into directory: URL,progress: @escaping Progress) async throws -> URL {
        let session = MediaFiles.session(idle:12,total:min(150,seconds))
        let request = MediaDownload(folder:directory,index:0,kind:.video,limit:bytes,
                                    directExclusions:export.directExclusions,report:progress)
        let start = ProcessInfo.processInfo.systemUptime
        var stored = 0
        defer {
            session.invalidateAndCancel()
            bytes -= max(stored,request.completedBytes)
            // Foreground waits and local transcoding don't consume network time.
            seconds -= ProcessInfo.processInfo.systemUptime-start
        }
        let output = try await request.start(url,in:session)
        stored = output.bytes
        return output.url
    }

    // Compare the original bytes before any local conversion. Some playback
    // URLs have no matching file metadata until the file itself is available.
    // Only positive matches with known ordinary files are meaningful here.
    private static func matchesOrdinary(_ file: URL,hashes: Set<String>) throws -> Bool {
        guard !hashes.isEmpty else { return false }
        let lengths = Set(hashes.map(\.utf8.count))
        var md5 = lengths.contains(32) ? Insecure.MD5():nil
        var sha1 = lengths.contains(40) ? Insecure.SHA1():nil
        var sha256 = lengths.contains(64) ? SHA256():nil
        let input = try FileHandle(forReadingFrom:file)
        defer { try? input.close() }
        while let chunk = try input.read(upToCount:512 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            md5?.update(data:chunk)
            sha1?.update(data:chunk)
            sha256?.update(data:chunk)
        }
        func known<D: Digest>(_ bytes: D) -> Bool {
            hashes.contains(bytes.map { String(format:"%02x",$0) }.joined())
        }
        if let md5, known(md5.finalize()) { return true }
        if let sha1, known(sha1.finalize()) { return true }
        if let sha256, known(sha256.finalize()) { return true }
        return false
    }

    func first(_ files: [MediaSource],expectedDuration: Double?,check: Check,progress: @escaping Progress,
               render: @escaping @MainActor @Sendable (Float) -> Void) async throws -> PreparedMedia {
        var last: Error = TransferError.fileExpired
        var candidates = 0
        for file in files where file.kind == .video {
            guard candidates < 6 else { break }
            guard file.mirrors.contains(where:{ !tried.contains($0) }) else { continue }
            candidates += 1
            mirrors: for url in file.mirrors where tried.insert(url).inserted {
                try await check()
                try checkBudget()
                let directory = folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
                try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,
                                                       attributes:[.protectionKey:FileProtectionType.complete])
                do {
                    await progress(0,0)
                    let input = try await fetch(url,into:directory,progress:progress)
                    try await check()
                    await render(0)
                    let output: PreparedMedia
                    switch export {
                    case let .video(size,ordinary):
                        if try Self.matchesOrdinary(input,hashes:ordinary.hashes) {
                            try? FileManager.default.removeItem(at:directory)
                            last = TransferError.ordinaryCopy
                            break mirrors
                        }
                        try await check()
                        let requirements = MediaFiles.VideoCheck(duration:expectedDuration,requiresAudio:file.requiresAudio)
                        output = try await MediaFiles.prepare(input,size:size,audio:false,check:requirements,progress:render)
                    case .audio:
                        // The containing asset is temporary. Only a verified
                        // M4A without a video track may leave this directory.
                        output = try await MediaFiles.prepare(input,size:.source,audio:true,check:nil,progress:render)
                    }
                    try await check()
                    return output
                } catch {
                    try? FileManager.default.removeItem(at:directory)
                    try Task.checkCancellation()
                    guard Self.retryable(error) else { throw error }
                    last = error
                    // Mirrors have the same tracks and duration. Once a
                    // mismatch is known, move directly to another rendition.
                    if let failure = error as? TransferError,
                       failure == .missingAudio || failure == .durationMismatch { break }
                    if case .audio = export, (error as? TransferError) == .missingTrack { break }
                }
            }
        }
        throw last
    }
}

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
        guard session.status == .completed else {
            if let error = session.error { throw error }
            throw TransferError.processing
        }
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
    fileprivate static func session(idle: TimeInterval,total: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = min(idle,total)
        config.timeoutIntervalForResource = total
        // A nil delegate queue guarantees serial delivery. Per-task delegates
        // validate redirects, limit transfer size and report actual progress.
        return URLSession(configuration:config)
    }
    static func collect(_ files: [MediaSource],into folder: URL,
                        check: @escaping @MainActor @Sendable () async throws -> Void,
                        progress: @escaping @MainActor @Sendable (Int,Int,Int64,Int64) -> Void) async throws -> [URL] {
        guard !files.isEmpty, files.count <= 100 else { throw JTError.invalid }
        let session = session(idle:25,total:240)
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
                try await check()
                let request = MediaDownload(folder:folder,index:index,kind:file.kind,limit:remaining) { bytes,expected in
                    progress(index+1,files.count,bytes,expected)
                }
                var stored = 0
                // Include partial or broken mirrors in the same budget.
                defer { remaining -= max(stored,request.completedBytes) }
                do {
                    let output = try await request.start(url,in:session)
                    stored = output.bytes
                    try Task.checkCancellation()
                    found = output.url
                    break
                } catch JTError.tooLarge { throw JTError.tooLarge }
                  catch let reason as CocoaError where reason.code == .fileWriteOutOfSpace { throw TransferError.noSpace }
                  catch let reason {
                    try Task.checkCancellation()
                    guard VideoAttempts.retryable(reason) else { throw reason }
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
                  CGImageSourceGetCount(src) > 0, CGImageSourceGetStatus(src) == .statusComplete,
                  let data = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                  CGImageSourceGetStatusAtIndex(src,0) == .statusComplete,
                  let w = data[kCGImagePropertyPixelWidth] as? Int, let h = data[kCGImagePropertyPixelHeight] as? Int,
                  w > 0, h > 0, w <= 24000, h <= 24000, w*h <= 100_000_000 else { throw TransferError.unsupported }
        }
        return (ext,size)
    }

    struct VideoCheck: Sendable {
        let duration: Double?
        let requiresAudio: Bool
    }

    private static func hasPlayableAudio(_ asset: AVURLAsset) async throws -> Bool {
        for audio in try await asset.loadTracks(withMediaType:.audio) {
            try Task.checkCancellation()
            guard try await audio.load(.isEnabled), try await audio.load(.isPlayable) else { continue }
            let length = try await audio.load(.timeRange).duration.seconds
            if length.isFinite, length > 0 { return true }
        }
        return false
    }

    private static func checkVideo(_ asset: AVURLAsset,_ check: VideoCheck) async throws -> CGSize {
        try Task.checkCancellation()
        guard try await !asset.load(.hasProtectedContent) else { throw TransferError.denied }
        let tracks = try await asset.loadTracks(withMediaType:.video)
        guard !tracks.isEmpty else { throw TransferError.missingTrack }
        guard try await asset.load(.isPlayable) else { throw TransferError.unsupported }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw TransferError.unsupported }
        // Ignore subsecond rounding and audio padding, but reject previews
        // even if the container carries the full-length audio track.
        let expected = check.duration.flatMap { $0.isFinite && $0 > 0 ? $0:nil } ?? duration
        let tolerance = min(expected * 0.2, max(0.5,min(2,expected * 0.03)))
        guard abs(duration-expected) <= tolerance else { throw TransferError.durationMismatch }
        var videoSize: CGSize?
        var shortTrack = false
        for track in tracks {
            try Task.checkCancellation()
            guard try await track.load(.isEnabled), try await track.load(.isPlayable) else { continue }
            let dimensions = try await track.load(.naturalSize)
            guard dimensions.width.isFinite, dimensions.height.isFinite,
                  dimensions.width > 0, dimensions.height > 0 else { continue }
            let length = try await track.load(.timeRange).duration.seconds
            guard length.isFinite, length > 0 else { continue }
            guard abs(length-expected) <= tolerance else { shortTrack = true; continue }
            // Some portrait files are stored in landscape with a quarter
            // turn in the track matrix. Report dimensions as displayed.
            if let t = try? await track.load(.preferredTransform), abs(t.b) > abs(t.a), abs(t.c) > abs(t.d) {
                videoSize = CGSize(width:dimensions.height,height:dimensions.width)
            } else { videoSize = dimensions }
            break
        }
        guard let dimensions = videoSize else {
            throw shortTrack ? TransferError.durationMismatch:TransferError.missingTrack
        }
        if check.requiresAudio, try await !hasPlayableAudio(asset) { throw TransferError.missingAudio }
        return dimensions
    }

    static func render(_ file: URL,size: VideoSize,audio: Bool,check: VideoCheck? = nil,
                       progress: @escaping @MainActor @Sendable (Float) -> Void) async throws -> URL {
        try await prepare(file,size:size,audio:audio,check:check,progress:progress).url
    }

    fileprivate static func prepare(_ file: URL,size: VideoSize,audio: Bool,check: VideoCheck?,
                                    progress: @escaping @MainActor @Sendable (Float) -> Void) async throws -> PreparedMedia {
        try Task.checkCancellation()
        let asset = AVURLAsset(url:file)
        let dimensions: CGSize?
        var outputCheck: VideoCheck?
        if let check, !audio {
            dimensions = try await checkVideo(asset,check)
        } else {
            guard try await !asset.load(.hasProtectedContent) else { throw TransferError.denied }
            let tracks = try await asset.loadTracks(withMediaType:audio ? .audio:.video)
            guard let track = tracks.first else { throw TransferError.missingTrack }
            dimensions = audio || size == .source ? nil:try await track.load(.naturalSize)
        }
        if !audio {
            guard size != .source, let dimensions else { return PreparedMedia(file,dimensions) }
            if size.fits(width:dimensions.width,height:dimensions.height) { return PreparedMedia(file,dimensions) }
            // A dedicated source may legitimately be silent. If it does
            // contain playable audio, resizing must not silently drop it.
            let preserveAudio = check?.requiresAudio == true ? true:try await hasPlayableAudio(asset)
            let duration: Double
            if let expected = check?.duration, expected.isFinite, expected > 0 { duration = expected }
            else { duration = try await asset.load(.duration).seconds }
            outputCheck = VideoCheck(duration:duration,requiresAudio:preserveAudio)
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
        if audio {
            let result = AVURLAsset(url:output)
            guard try await result.load(.isPlayable),
                  try await result.loadTracks(withMediaType:.video).isEmpty,
                  try await hasPlayableAudio(result)
                else { throw TransferError.missingTrack }
            return PreparedMedia(output)
        }
        guard let outputCheck else { throw TransferError.processing }
        let actual = try await checkVideo(AVURLAsset(url:output),outputCheck)
        guard size.fits(width:actual.width,height:actual.height) else { throw TransferError.unsupported }
        return PreparedMedia(output,actual)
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

    init(in view: UIView,text: String,cancel action: (() -> Void)? = nil,undo: (() -> Void)? = nil) {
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
            Self.current?.removeFromSuperview()
            Self.activeTransfer = self
            wheel.color = .white
            wheel.isAccessibilityElement = false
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
        } else { isUserInteractionEnabled = undo != nil }
        title.numberOfLines = 0
        title.font = TypeScale.text(14,weight:550)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = .white
        title.text = text
        title.textAlignment = .center
        row.addArrangedSubview(title)
        if action != nil { row.addArrangedSubview(cancel) }
        if let undo {
            let button = Control(type:.custom)
            button.setTitle(tr("Отменить","Undo"),for:.normal)
            button.accessibilityIdentifier = "sg.ghostbase.jerktok.undo"
            button.setTitleColor(.white,for:.normal)
            button.setTitleColor(.lightGray,for:.highlighted)
            button.titleLabel?.font = TypeScale.text(14,weight:700)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.setContentCompressionResistancePriority(.required,for:.horizontal)
            button.addAction(UIAction { [weak self] _ in
                guard let self, self.superview != nil, Self.current === self else { return }
                self.removeFromSuperview()
                undo()
            },for:.touchUpInside)
            row.addArrangedSubview(button)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive = true
            button.widthAnchor.constraint(greaterThanOrEqualToConstant:48).isActive = true
        }
        addSubview(row)
        host.addSubview(self)
        let safe = host.safeAreaLayoutGuide
        let bottom = bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:action != nil ? -98:-74)
        if let active = Self.activeTransfer, active !== self, active.superview === host {
            // Handle a multi-line transfer title or an accessibility text size.
            bottom.priority = .defaultHigh
            bottomAnchor.constraint(equalTo:active.topAnchor,constant:-10).isActive = true
        }
        let padding: CGFloat = action == nil && undo == nil ? 12:4
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo:safe.centerXAnchor),
            bottom,
            leadingAnchor.constraint(greaterThanOrEqualTo:safe.leadingAnchor,constant:16),
            widthAnchor.constraint(lessThanOrEqualToConstant:480),
            row.leadingAnchor.constraint(equalTo:leadingAnchor,constant:16),
            row.trailingAnchor.constraint(equalTo:trailingAnchor,constant:action == nil ? -16:-3),
            row.topAnchor.constraint(equalTo:topAnchor,constant:padding),
            row.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-padding)
        ])
        if action != nil {
            progress.translatesAutoresizingMaskIntoConstraints = false
            progress.trackTintColor = UIColor.white.withAlphaComponent(0.18)
            progress.progressTintColor = UIColor(Model.shared.config.tint)
            progress.isAccessibilityElement = false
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
        let hint = undo == nil ? "":tr(". Можно отменить.",". Undo available.")
        UIAccessibility.post(notification:.announcement,argument:text+hint)
    }
    required init?(coder: NSCoder) { nil }
    func update(_ text: String,fraction: Float? = nil) {
        guard superview != nil else { return }
        if title.text != text { title.text = text }
        guard let fraction, fraction.isFinite, cancel.isEnabled else {
            progress.isHidden = true
            if !wheel.isAnimating { wheel.startAnimating() }
            return
        }
        if wheel.isAnimating { wheel.stopAnimating() }
        let value = min(1,max(0,fraction))
        let animate = !UIAccessibility.isReduceMotionEnabled && !progress.isHidden && progress.progress < value
        progress.isHidden = false
        progress.setProgress(value,animated:animate)
    }
    static func show(_ text: String,in view: UIView? = nil,undo: (() -> Void)? = nil) {
        show(text,in:view,transferResult:false,undo:undo)
    }
    fileprivate static func show(_ text: String,in view: UIView?,transferResult: Bool,undo: (() -> Void)? = nil) {
        guard let view = view ?? Host.instance.top?.viewIfLoaded else { return }
        current?.removeFromSuperview()
        let note = Notice(in:view,text:text,undo:undo)
        current = note
        let delay = undo == nil ? 2.6:(UIAccessibility.isVoiceOverRunning ? 12.0:5.0)
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak note] in
            guard let note, note.superview != nil else { return }
            if transferResult, UIApplication.shared.applicationState != .active {
                // The app resigned active just after displaying this result.
                Transfer.report(text,in:note.window)
                note.removeFromSuperview()
                return
            }
            if UIAccessibility.isReduceMotionEnabled { note.removeFromSuperview() }
            else { UIView.animate(withDuration:0.2,animations:{ note.alpha = 0 },completion:{ _ in note.removeFromSuperview() }) }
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
    private let expected: Int
    private let detail: String
    init(_ folder: URL,picker: UIDocumentPickerViewController,window: UIWindow,expected: Int,detail: String) {
        self.folder = folder
        self.expected = expected
        self.detail = detail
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
        let count = Set(urls).count
        if count == expected { finish(tr("Сохранено в «Файлы»","Saved to Files")+detail) }
        else if count == 0 { finish(tr("«Файлы» не подтвердили сохранение","Files didn’t confirm the save")) }
        else { finish(tr("Подтверждено файлов \(count) из \(expected)","Files confirmed \(count) of \(expected)")) }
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
    private static func updateFile(_ note: Notice,label: String,bytes: Int64,expected: Int64) {
        if expected > 0 {
            let fraction = min(1,max(0,Float(bytes)/Float(expected)))
            note.update(label + " · \(Int(fraction*100))%",fraction:fraction)
        } else if bytes > 0 {
            let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
            note.update(label + " · " + bytes.formatted(.byteCount(style:.file).locale(locale)))
        } else { note.update(label) }
    }

    private static func prepareVideo(_ files: [MediaSource],into folder: URL,export: VideoAttempts.Export,
                                     note: Notice,label: String,stillCurrent: Media.Validity?,
                                     expectedDuration: Double? = nil) async throws -> PreparedMedia {
        let attempts = VideoAttempts(folder:folder,export:export)
        let phase: String
        switch export {
        case .audio: phase = tr("Извлекаем звук","Extracting audio")
        case .video(.source,_): phase = tr("Проверяем видео","Checking video")
        case .video: phase = tr("Готовим видео","Preparing video")
        }
        let check: VideoAttempts.Check = {
            guard await foreground(), note.cancel.isEnabled else { throw CancellationError() }
            guard note.window != nil, stillCurrent?() != false else { throw TransferError.itemChanged }
        }
        return try await attempts.first(files,expectedDuration:expectedDuration,check:check,progress:{ bytes,expected in
            guard mayUpdate(note,stillCurrent) else { return }
            updateFile(note,label:label,bytes:bytes,expected:expected)
        },render:{ fraction in
            guard mayUpdate(note,stillCurrent), fraction.isFinite, (0...1).contains(fraction) else { return }
            if fraction == 0 { note.update(phase) }
            else { note.update(phase+" · \(Int(fraction*100))%",fraction:fraction) }
        })
    }

    static func saveVideo(_ options: [DirectVideo],from view: UIView,size: VideoSize,
                          stillCurrent: @escaping Media.Validity,expectedDuration: Double?,excluding ordinary: VideoExclusions) {
        guard !options.isEmpty, stillCurrent() else { return }
        let label = tr("Сохраняем видео","Saving video")
        run(from:view,kind:.video,audio:false,destination:nil,title:label,stillCurrent:stillCurrent) { folder,note in
            let file = try await prepareVideo(options.map(\.file),into:folder,export:.video(size,excluding:ordinary),
                                              note:note,label:label,stillCurrent:stillCurrent,expectedDuration:expectedDuration)
            return [file]
        }
    }

    static func start(_ files: [MediaSource],from view: UIView,audio: Bool = false,destination: SaveTo? = nil,
                      stillCurrent: Media.Validity? = nil) {
        guard let kind = files.first?.kind, files.count <= 100,
              kind == .video ? (audio && files.count <= 3):!audio,
              files.allSatisfy({ $0.kind == kind }) else { return }
        let label = audio ? tr("Загрузка видео","Downloading video"):tr("Сохраняем…","Saving…")
        run(from:view,kind:kind,audio:audio,destination:destination,title:label,stillCurrent:stillCurrent) { folder,note in
            if audio {
                let track = try await prepareVideo(files,into:folder,export:.audio,note:note,label:label,stillCurrent:stillCurrent)
                return [track]
            }
            let urls = try await MediaFiles.collect(files,into:folder,check:{
                guard await foreground(), note.cancel.isEnabled else { throw CancellationError() }
                guard note.window != nil, stillCurrent?() != false else { throw TransferError.itemChanged }
            }) { n,count,bytes,expected in
                guard mayUpdate(note,stillCurrent) else { return }
                if count > 1 {
                    let part = expected > 0 ? min(1,max(0,Float(bytes)/Float(expected))):0
                    note.update(tr("Фото \(n) из \(count)","Photo \(n) of \(count)"),fraction:(Float(n-1)+part)/Float(count))
                } else { updateFile(note,label:label,bytes:bytes,expected:expected) }
            }
            guard await foreground() else { throw CancellationError() }
            guard stillCurrent?() != false else { throw TransferError.itemChanged }
            return urls.map { PreparedMedia($0) }
        }
    }
    static func image(_ image: UIImage,from view: UIView,stillCurrent: Media.Validity? = nil) {
        run(from:view,kind:.image,audio:false,destination:nil,title:nil,stillCurrent:stillCurrent) { folder,_ in
            guard let pixels = image.cgImage, pixels.width * pixels.height <= 32_000_000 else { throw JTError.tooLarge }
            let bytes = await Task.detached(priority:.userInitiated) { image.pngData() }.value
            guard let bytes else { throw TransferError.unsupported }
            return [PreparedMedia(try await MediaFiles.storeImage(bytes,into:folder))]
        }
    }
    private static func run(from view: UIView,kind: MediaSource.Kind,audio: Bool,destination: SaveTo?,title: String?,
                            stillCurrent: Media.Validity? = nil,
                            collect: @escaping @MainActor (URL,Notice) async throws -> [PreparedMedia]) {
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
                let detail = prepared.first?.detail ?? ""
                let urls = try await MediaFiles.nameExports(prepared.map(\.url))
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
                        report(tr("Сохранено в «Фото»","Saved to Photos")+detail,in:window)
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
                                if !(await deliver(urls,folder:folder,into:.files,window:window,
                                                   stillCurrent:stillCurrent,detail:detail)) {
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
                handedOff = await deliver(urls,folder:folder,into:target,window:window,stillCurrent:stillCurrent,detail:detail)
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
                                stillCurrent: Media.Validity?,detail: String) async -> Bool {
        guard let top = await presenter(in:window,saving:true), !Task.isCancelled, stillCurrent?() != false else { return false }
        if destination == .share {
            return Media.share(files,from:top.view) { try? FileManager.default.removeItem(at:folder) }
        }
        let picker = UIDocumentPickerViewController(forExporting:files,asCopy:true)
        let delegate = FileExport(folder,picker:picker,window:window,expected:files.count,detail:detail)
        picker.delegate = delegate
        top.present(picker,animated:true)
        guard picker.presentingViewController != nil else { delegate.finish(); return false }
        picker.presentationController?.delegate = delegate
        return true
    }
    private static func message(_ error: Error) -> String {
        switch error {
        case TransferError.missingAudio:
            return tr("В этой копии нет звука. Видео не сохранено.","This copy has no audio. The video wasn’t saved.")
        case TransferError.durationMismatch:
            return tr("Длительность файла не совпадает с роликом. Видео не сохранено.","The file length didn’t match this video. Nothing was saved.")
        case is CancellationError: return cancelled
        case TransferError.ordinaryCopy: return Media.noClean
        case TransferError.denied: return tr("Доступ к файлу запрещён","File access is restricted")
        case TransferError.limited: return tr("Слишком много запросов. Повторите позже.","Too many requests. Try again later.")
        case TransferError.timedOut: return tr("Загрузка заняла слишком много времени","The download timed out")
        case TransferError.processing: return tr("Не удалось обработать файл","Couldn’t process this file")
        case let e as AVError where e.code == .diskFull: return message(TransferError.noSpace)
        case let e as AVError where e.code == .outOfMemory: return tr("Недостаточно памяти для обработки файла","Not enough memory to process the file")
        case let e as AVError where e.code == .contentIsProtected: return message(TransferError.denied)
        case let e as AVError where VideoAttempts.retryable(e): return message(TransferError.unsupported)
        case let e as CocoaError where e.code == .fileWriteOutOfSpace: return message(TransferError.noSpace)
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
