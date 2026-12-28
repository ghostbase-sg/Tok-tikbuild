// Only linked by the Simulator workflow. Exercise the shipping UIKit control,
// SwiftUI settings, media validators and AVFoundation exporter with local inputs.
import UIKit
import AVFoundation
import Photos

@MainActor
enum NativeChecks {
    // The test runner writes in its own simulator container, terminates the
    // entire process and reopens the production store in the next launch.
    static func writeChat() async {
        let store = TextCache.store
        let version = ChatLock.historyRevision
        await store.capture(["local","sent"],thread:"first",body:"Встреча в пятницу",date:Date(),outgoing:true,revision:version)
        await store.capture(["other"],thread:"second",body:"Another chat",date:Date(),outgoing:false,revision:version)
        await store.flush()
    }

    static func verifyChat() async throws {
        let store = TextCache.store
        let version = ChatLock.historyRevision
        let (_,reply) = try await store.history("first",selected:["sent"],revision:version)
        precondition(reply?.body == "Встреча в пятницу" && reply?.recalled == true)
        let wrong = await store.recall(["sent"],thread:"second",revision:version)
        precondition(wrong == nil)
        try await store.erase("first")
        precondition(ChatLock.historyRevision != version)
        await store.capture(["late"],thread:"first",body:"Delayed",date:Date(),outgoing:true,revision:version)
        await store.releaseMemory()
        let (first,_) = try await store.history("first",selected:[],revision:ChatLock.historyRevision)
        let (second,_) = try await store.history("second",selected:[],revision:ChatLock.historyRevision)
        precondition(first.isEmpty && second.map(\.body) == ["Another chat"])
        try await store.erase()
        let (empty,_) = try await store.history("second",selected:[],revision:ChatLock.historyRevision)
        precondition(empty.isEmpty)
    }

    static func settings(_ window: UIWindow) async {
        let vc = UIViewController()
        let list = UICollectionView(frame:window.bounds,collectionViewLayout:UICollectionViewFlowLayout())
        list.contentInsetAdjustmentBehavior = .never
        list.contentInset.top = 8
        vc.view = list
        window.rootViewController = vc
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        SettingsRow.install(in:list,owner:vc)
        let inset = list.contentInset.top
        precondition(inset > 52)
        SettingsRow.install(in:list,owner:vc)
        let items = list.subviews.compactMap { $0 as? SettingsRow }
        precondition(items.count == 1 && list.contentInset.top == inset)
        list.contentInset.top = 8
        list.setContentOffset(CGPoint(x:0,y:-8),animated:false)
        SettingsRow.install(in:list,owner:vc)
        window.layoutIfNeeded()
        let row = items[0]
        precondition(abs(list.contentInset.top-inset) < 0.1 && row.displayed)
        let center = CGPoint(x:row.frame.midX,y:row.frame.midY)
        precondition(list.hitTest(center,with:nil) === row)
        row.sendActions(for:.touchUpInside)
        for _ in 0..<80 {
            if vc.presentedViewController?.viewIfLoaded?.window === window, vc.transitionCoordinator == nil { break }
            try? await Task.sleep(nanoseconds:100_000_000)
        }
        guard let presented = vc.presentedViewController, Host.instance.presented === presented,
              presented.viewIfLoaded?.window === window else { fatalError("Settings didn't open from their row") }
        await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
            presented.dismiss(animated:false) { done.resume() }
        }
        precondition(vc.presentedViewController == nil)
        // The shipping feed button should keep a full hit target across
        // size changes. Recycling the cell must leave no guides behind.
        let surface = UIView(frame:CGRect(x:0,y:0,width:390,height:844))
        _ = surface.safeAreaLayoutGuide
        let guides = surface.layoutGuides.count
        for side in [true,false] {
            for position in [0.0,0.5,1.0] {
                let effect = Effect()
                let button = Control(type:.custom)
                effect.placeTools(button,in:surface,left:side,position:position)
                for size in [CGSize(width:390,height:844),CGSize(width:844,height:390),CGSize(width:320,height:170)] {
                    surface.frame.size = size
                    surface.setNeedsLayout()
                    surface.layoutIfNeeded()
                    precondition(button.bounds.size == CGSize(width:44,height:44))
                    precondition(surface.bounds.contains(button.frame))
                    precondition(surface.hitTest(button.center,with:nil) === button)
                }
                effect.undo()
                precondition(surface.subviews.isEmpty && surface.layoutGuides.count == guides)
            }
        }
        // A regional tab can disappear and reappear. Editing the two
        // remaining destinations must keep its slot and one way out.
        let routes = TokTab.hidden(["Главная","Профиль"],among:["home","+","profile"])
        precondition(routes == ["home"])
        let order = TokTab.mergedOrder(["Профиль","Главная"],preserving:["home","shop","profile"])
        precondition(order.map(TokTab.key) == ["profile","shop","home"])
        for locale in [LocaleChoice.ru,.en] {
            var c = Settings()
            c.language = locale
            Model.shared.config = c
            let expected = locale == .ru ? "Сохранить":"Save"
            let translated = await Task.detached { tr("Сохранить","Save") }.value
            precondition(translated == expected && Model.shared.ru == (locale == .ru))
            Model.shared.setPinned(.saveAudio,true)
            Model.shared.setPinned(.saveAudio,true)
            precondition(Model.shared.config.pinned == [.saveAudio])
            Model.shared.toggle(.saveAudio).wrappedValue = true
            precondition(Model.shared.config.extraPostActions)
            let saved = Model().config
            precondition(saved[.saveAudio] && saved.pinned == [.saveAudio] && saved.language == locale)
            // A UI-only pin must not interrupt a video or close an active chat.
            var change = saved
            change.pinned = [.favorite]
            precondition(!HostChanges(from:saved,to:change).refreshes("post"))
            change[.exactTime] = true
            let messageChange = HostChanges(from:saved,to:change)
            precondition(!messageChange.refreshes("post") && messageChange.refreshes("message"))
            change[.progress] = true
            precondition(HostChanges(from:saved,to:change).refreshes("post"))
            Model.shared.toggle(.saveAudio).wrappedValue = false
            let quick = Model().config
            precondition(!quick.extraPostActions && !quick.wantsPlayer && quick.videoSize == nil)
            precondition(quick.pinned == [.saveAudio] && !quick[.saveAudio] && !quick[.saveImages])
            for query in ["без водяного знака","no watermark"] {
                let hits = SearchEntry.find(query)
                precondition(hits.contains { $0.section == .media && $0.key == nil })
                precondition(hits.contains { $0.section == .media && $0.target(quick) == "videoQuality" })
            }
            Model.shared.setPinned(.live,true)
            Model.shared.changePin(.ads,replacing:.live)
            Model.shared.movePin(.ads,by:-1)
            precondition(Model().config.pinned == [.ads,.saveAudio])
            Model.shared.movePin(.ads,by:-1)
            precondition(Model.shared.config.pinned == [.ads,.saveAudio])
            var personal = quick
            personal[.words] = ["private word"]
            personal[.authors] = ["example"]
            personal[.hiddenTabs] = ["shop"]
            let shared = personal.replacingPersonalLists(with:Settings())
            precondition(shared.personalListCount == 0 && shared[.hiddenTabs] == ["shop"])
            precondition(shared.replacingPersonalLists(with:personal) == personal)
            precondition(SearchEntry.find("faceid").contains { $0.flag == .lockChats })
            precondition(SearchEntry.find("cookie").contains { $0.section == .look })
            let flags = Set(Panel.allCases.flatMap(\.flags))
            precondition(flags == Set(Flag.allCases), "A switch cannot be found in settings")
            precondition(Set(Panel.confirm.flags).count == 8)
            precondition(Panel.confirm.flags.allSatisfy { !$0.confirmText.verb.isEmpty && !$0.confirmText.question.isEmpty })
        }
        Model.shared.config = Settings()
    }
}

enum ExportChecks {
    // Both local tracks are made by this test. Validate that the exact
    // production checks that reject a silent variant also accept a complete
    // file, and preserve its sound through a resize.
    private static func withAudio(movie: URL,audio: URL,folder: URL) async throws {
        let composition = AVMutableComposition()
        for (kind,url) in [(AVMediaType.video,movie),(.audio,audio)] {
            let asset = AVURLAsset(url:url)
            guard let track = try await asset.loadTracks(withMediaType:kind).first,
                  let target = composition.addMutableTrack(withMediaType:kind,preferredTrackID:kCMPersistentTrackID_Invalid)
                else { throw JTError.missing }
            let range = try await track.load(.timeRange)
            try target.insertTimeRange(range,of:track,at:.zero)
        }
        let output = folder.appendingPathComponent("source.mp4")
        guard let session = AVAssetExportSession(asset:composition,presetName:AVAssetExportPresetPassthrough)
            else { throw JTError.unavailable }
        session.outputURL = output
        session.outputFileType = .mp4
        await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
            session.exportAsynchronously { done.resume() }
        }
        guard session.status == .completed else { throw session.error ?? JTError.invalid }
        let expected = MediaFiles.VideoCheck(duration:1,requiresAudio:true)
        let original = try await MediaFiles.render(output,size:.source,audio:false,check:expected) { _ in }
        let encoded = try await MediaFiles.render(output,size:.hd720,audio:false,check:expected) { _ in }
        guard original == output && encoded != original else { throw JTError.invalid }
    }

    private static func movie(at url: URL,width: Int,height: Int) async throws {
        let writer = try AVAssetWriter(outputURL:url,fileType:.mp4)
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:[
            AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:nil)
        guard writer.canAdd(input) else { throw JTError.unavailable }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? JTError.unavailable }
        writer.startSession(atSourceTime:.zero)
        for frame in 0..<4 {
            var buffer: CVPixelBuffer?
            guard CVPixelBufferCreate(kCFAllocatorDefault,width,height,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess,
                  let buffer else { throw JTError.invalid }
            CVPixelBufferLockBaseAddress(buffer,[])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base,Int32(50+frame*45),CVPixelBufferGetBytesPerRow(buffer)*height)
            }
            CVPixelBufferUnlockBaseAddress(buffer,[])
            for _ in 0..<150 {
                if input.isReadyForMoreMediaData { break }
                try await Task.sleep(nanoseconds:20_000_000)
            }
            guard input.isReadyForMoreMediaData,
                  adaptor.append(buffer,withPresentationTime:CMTime(value:Int64(frame),timescale:4)) else {
                writer.cancelWriting()
                throw JTError.unavailable
            }
        }
        writer.endSession(atSourceTime:CMTime(value:1,timescale:1))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? JTError.invalid }
    }
    private static func silence(at file: URL) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate:44100,channels:1),
              let samples = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:44100),
              let data = samples.floatChannelData else { throw JTError.invalid }
        samples.frameLength = 44100
        data[0].update(repeating:0,count:44100)
        let writer = try AVAudioFile(forWriting:file,settings:format.settings)
        try writer.write(from:samples)
    }
    static func media(writePhotos: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let bytes = await MainActor.run {
            UIGraphicsImageRenderer(size:CGSize(width:32,height:32)).pngData { ctx in
                UIColor.systemTeal.setFill()
                ctx.fill(CGRect(x:0,y:0,width:32,height:32))
            }
        }
        let image = try await MediaFiles.storeImage(bytes,into:root)
        let copy = try Data(contentsOf:image)
        precondition(copy == bytes)
        do {
            _ = try MediaFiles.inspect(image,kind:.video,limit:10_000_000)
            throw JTError.invalid
        } catch TransferError.unsupported {}
        if writePhotos {
            // Only the ephemeral CI simulator grants add-only access. No
            // library enumeration, fetch, deletion or a read permission prompt.
            guard PHPhotoLibrary.authorizationStatus(for:.addOnly) == .authorized else {
                throw TransferError.noPermission
            }
            let second = root.appendingPathComponent("second.png")
            let secondBytes = await MainActor.run {
                UIGraphicsImageRenderer(size:CGSize(width:64,height:36)).pngData { ctx in
                    UIColor.systemIndigo.setFill()
                    ctx.fill(CGRect(x:0,y:0,width:64,height:36))
                }
            }
            try secondBytes.write(to:second,options:.atomic)
            let album = try await MediaFiles.nameExports([image,second])
            guard album.count == 2, album[0].lastPathComponent.hasSuffix("-001.png"),
                  album[1].lastPathComponent.hasSuffix("-002.png"),
                  try Data(contentsOf:album[0]) == bytes,
                  try Data(contentsOf:album[1]) == secondBytes else { throw JTError.invalid }
            do {
                try await MediaFiles.addToPhotos(album,video:false,stillCurrent:{ false })
                throw JTError.invalid
            } catch TransferError.itemChanged {}
            try await MediaFiles.addToPhotos(album,video:false,stillCurrent:{ true })
        }
        let voice = root.appendingPathComponent("track.caf")
        try silence(at:voice)
        let audio = try await MediaFiles.render(voice,size:.source,audio:true) { _ in }
        for (w,h) in [(900,1600),(1600,900)] {
            let folder = root.appendingPathComponent(String(w),isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let file = folder.appendingPathComponent("clip.mp4")
            try await movie(at:file,width:w,height:h)
            _ = try MediaFiles.inspect(file,kind:.video,limit:10_000_000)
            // Validate actual video streams, including both ways a rendition
            // can be an incomplete substitute for the requested clip.
            do {
                _ = try await MediaFiles.render(file,size:.source,audio:false,
                    check:.init(duration:1,requiresAudio:true)) { _ in }
                throw JTError.invalid
            } catch TransferError.missingAudio {}
            do {
                _ = try await MediaFiles.render(file,size:.source,audio:false,
                    check:.init(duration:10,requiresAudio:false)) { _ in }
                throw JTError.invalid
            } catch TransferError.durationMismatch {}
            let full = MediaFiles.VideoCheck(duration:1,requiresAudio:false)
            let original = try await MediaFiles.render(file,size:.source,audio:false,check:full) { _ in }
            let smaller = try await MediaFiles.render(file,size:.hd720,audio:false,check:full) { _ in }
            let noUpscale = try await MediaFiles.render(file,size:.hd1080,audio:false) { _ in }
            guard original == file, smaller != file, noUpscale == file else { throw JTError.invalid }
            let asset = AVURLAsset(url:smaller)
            guard let video = try await asset.loadTracks(withMediaType:.video).first else { throw JTError.missing }
            let dimensions = try await video.load(.naturalSize)
            let transform = try await video.load(.preferredTransform)
            let size = dimensions.applying(transform)
            let width = abs(size.width), height = abs(size.height)
            guard width > 0, height > 0, min(width,height) <= 720, max(width,height) <= 1280,
                  (width < height) == (w < h) else { throw JTError.invalid }
            do {
                _ = try await MediaFiles.render(file,size:.source,audio:true) { _ in }
                throw JTError.invalid
            } catch TransferError.missingTrack {}
            if w < h {
                let combined = root.appendingPathComponent("combined",isDirectory:true)
                try FileManager.default.createDirectory(at:combined,withIntermediateDirectories:true)
                try await withAudio(movie:file,audio:audio,folder:combined)
            }
            if writePhotos {
                let ready = try await MediaFiles.nameExports([w < h ? smaller:original])
                try await MediaFiles.addToPhotos(ready,video:true,stillCurrent:{ true })
            }
        }
        let clip = AVURLAsset(url:audio)
        guard audio.pathExtension == "m4a", try await !clip.loadTracks(withMediaType:.audio).isEmpty,
              try await clip.loadTracks(withMediaType:.video).isEmpty else { throw JTError.invalid }
    }
}
