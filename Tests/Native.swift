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

    // Real, scrollable UIKit lists let the tests distinguish preserving a
    // scrolled position from keeping the first row pinned at the top.
    @MainActor
    private final class Rows: NSObject, UICollectionViewDataSource, UITableViewDataSource {
        func collectionView(_ list: UICollectionView,numberOfItemsInSection section: Int) -> Int { 180 }
        func collectionView(_ list: UICollectionView,cellForItemAt path: IndexPath) -> UICollectionViewCell {
            list.dequeueReusableCell(withReuseIdentifier:"setting",for:path)
        }
        func tableView(_ list: UITableView,numberOfRowsInSection section: Int) -> Int { 1 }
        func tableView(_ list: UITableView,cellForRowAt path: IndexPath) -> UITableViewCell {
            list.dequeueReusableCell(withIdentifier:"comment",for:path)
        }
    }

    private static func checkRow(_ window: UIWindow,source: Rows) async {
        let vc = UIViewController()
        window.rootViewController = vc
        if !window.isKeyWindow { window.makeKeyAndVisible() }
        // The row may present immediately, so let UIKit attach its presenter
        // before sending the first touch or accessibility activation.
        await withCheckedContinuation { (done:CheckedContinuation<Void,Never>) in
            DispatchQueue.main.async { done.resume() }
        }
        window.layoutIfNeeded()
        let base = UIEdgeInsets(top:8,left:3,bottom:15,right:4)
        func makeList(_ inset:UIEdgeInsets) -> UICollectionView {
            let layout = UICollectionViewFlowLayout()
            layout.itemSize = CGSize(width:120,height:52)
            let list = UICollectionView(frame:vc.view.bounds,collectionViewLayout:layout)
            list.contentInsetAdjustmentBehavior = .never
            list.contentInset = inset
            list.register(UICollectionViewCell.self,forCellWithReuseIdentifier:"setting")
            list.dataSource = source
            vc.view.addSubview(list)
            list.layoutIfNeeded()
            list.setContentOffset(CGPoint(x:-inset.left,y:-inset.top),animated:false)
            return list
        }
        let list = makeList(base)
        SettingsRow.install(in:list,owner:vc)
        let extra = list.contentInset.top-base.top
        precondition(extra >= 44)
        func at(_ list:UICollectionView,_ offset:CGPoint) -> Bool {
            abs(list.contentOffset.y-offset.y) < 0.5 && abs(list.contentOffset.x-offset.x) < 0.5
        }
        @discardableResult
        func verify(_ target:UICollectionView,native:CGFloat) -> SettingsRow {
            SettingsRow.install(in:target,owner:vc)
            SettingsRow.install(in:target,owner:vc)
            target.layoutIfNeeded()
            let items = target.subviews.compactMap { $0 as? SettingsRow }
            precondition(items.count == 1, "Duplicate settings entry")
            let row = items[0], insets = target.contentInset
            precondition(abs(insets.top-native-extra) < 0.1, "Settings inset drifted")
            precondition(insets.left == base.left && insets.right == base.right && insets.bottom == base.bottom)
            precondition(row.bounds.height >= 44 && row.frame.minX >= 0 && row.frame.maxX <= target.bounds.width+0.5)
            precondition(row.isAccessibilityElement && row.accessibilityTraits.contains(.button) && row.accessibilityLabel == "JerkTok")
            return row
        }
        verify(list,native:8)
        list.contentInset.top += 13
        verify(list,native:21)
        list.contentInset.top -= 5
        verify(list,native:16)
        list.contentInset.top = base.top
        list.setContentOffset(CGPoint(x:-base.left,y:-base.top),animated:false)
        verify(list,native:8)
        precondition(abs(list.contentOffset.y+base.top+extra) < 0.5)
        let originalSize = list.frame.size
        for size in [CGSize(width:originalSize.height,height:originalSize.width),originalSize] {
            list.frame.size = size
            list.collectionViewLayout.invalidateLayout()
            list.layoutIfNeeded()
            list.setContentOffset(CGPoint(x:-base.left,y:60),animated:false)
            let offset = list.contentOffset
            precondition(offset.y > 0)
            let row = verify(list,native:8)
            precondition(at(list,offset) && row.bounds.width > size.width/2)
        }
        // Replace the list after a host adjustment made between appearances.
        list.contentInset.top += 6
        let replacement = makeList(list.contentInset)
        let entry = verify(replacement,native:14)
        precondition(!list.subviews.contains { $0 is SettingsRow } && abs(list.contentInset.top-14) < 0.1)
        list.removeFromSuperview()
        replacement.setContentOffset(CGPoint(x:-base.left,y:60),animated:false)
        let offset = replacement.contentOffset
        entry.removeFromSuperview()
        precondition(abs(replacement.contentInset.top-14) < 0.1 && at(replacement,offset))
        verify(replacement,native:14)
        precondition(at(replacement,offset))
        replacement.setContentOffset(CGPoint(x:-base.left,y:-replacement.adjustedContentInset.top),animated:false)
        for voiceOver in [false,true] {
            let row = verify(replacement,native:14)
            let center = CGPoint(x:row.frame.midX,y:row.frame.midY)
            precondition(row.displayed && replacement.hitTest(center,with:nil) === row)
            if voiceOver {
                let accepted = row.accessibilityActivate()
                precondition(accepted)
            } else { row.sendActions(for:.touchUpInside) }
            for _ in 0..<80 {
                if let presented = vc.presentedViewController, presented.viewIfLoaded?.window === window,
                   !presented.isBeingPresented, presented.transitionCoordinator == nil, vc.transitionCoordinator == nil { break }
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            guard let presented = vc.presentedViewController, Host.instance.presented === presented,
                  presented.viewIfLoaded?.window === window else { fatalError("Settings didn't open from their row") }
            await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
                presented.dismiss(animated:false) { done.resume() }
            }
            for _ in 0..<40 {
                if Host.instance.presented == nil, vc.viewIfLoaded?.window === window { break }
                try? await Task.sleep(nanoseconds:50_000_000)
            }
            precondition(vc.presentedViewController == nil && Host.instance.presented == nil)
            verify(replacement,native:14)
            precondition(abs(replacement.contentOffset.y+replacement.adjustedContentInset.top) < 0.5)
        }
    }

    private final class CommentPanel: NSObject {
        @objc weak var listTableView: UITableView?
    }

    private static func checkCommentBackdrop(_ window:UIWindow,source:Rows) {
        // Old backups store opacity, while the new slider presents transparency.
        let saved = Data(#"{"schema":1,"language":"ru","enabled":["saveMedia"],"lists":{},"accent":"rose","mine":"system","others":"system","myRadius":0.3,"otherRadius":0.3,"opacity":0.4,"speed":1}"#.utf8)
        guard let old = try? Settings.decode(saved), old.opacity == 0.4 else { fatalError("Build 4 comment opacity changed") }
        let prior = Model.shared.config
        let root = UIView(frame:window.bounds)
        window.addSubview(root)
        defer { root.removeFromSuperview(); Model.shared.config = prior }
        let wrapper = UIView(frame:root.bounds)
        root.addSubview(wrapper)
        let table = UITableView(frame:wrapper.bounds,style:.plain)
        wrapper.addSubview(table)
        table.contentInsetAdjustmentBehavior = .never
        table.register(UITableViewCell.self,forCellReuseIdentifier:"comment")
        table.rowHeight = 100
        table.dataSource = source
        let background = UIView(frame:table.bounds)
        table.backgroundView = background
        let header = UITableViewHeaderFooterView(reuseIdentifier:"header")
        header.frame = CGRect(x:0,y:0,width:table.bounds.width,height:44)
        table.tableHeaderView = header
        table.reloadData()
        table.layoutIfNeeded()
        guard let row = table.cellForRow(at:IndexPath(row:0,section:0)) else { fatalError("Missing native comment cell") }
        let headerBacking = UIView(frame:header.bounds)
        header.backgroundView = headerBacking
        let rowBacking = UIView(frame:row.bounds)
        row.backgroundView = rowBacking
        let planes = [root,wrapper,table,background,row,rowBacking,row.contentView,headerBacking,header.contentView]
        for plane in planes { plane.backgroundColor = .white }
        let before = planes.map(\.backgroundColor)
        let title = UILabel(), text = UILabel(), sticker = UIView(), button = UIButton(type:.custom)
        let avatar = UIImageView(image:UIImage(systemName:"person.circle.fill"))
        let art = UIImageView(image:UIImage(systemName:"star.fill"))
        title.text = "Comments"
        header.contentView.addSubview(title)
        text.text = "Обычный комментарий"
        button.setTitle("Reply",for:.normal)
        for v in [text,avatar,sticker,button] as [UIView] { row.contentView.addSubview(v) }
        sticker.addSubview(art)
        let foreground: [UIView] = [title,text,avatar,sticker,art,button]
        for (i,view) in foreground.enumerated() {
            view.frame = CGRect(x:CGFloat(i*24),y:2,width:22,height:22)
            view.backgroundColor = .cyan
        }
        art.frame = sticker.bounds
        avatar.alpha = 0.75
        let images = (avatar.image,art.image)
        let members = planes + [header] + foreground
        let alpha = members.map(\.alpha)
        func unchangedContent() {
            precondition(members.map(\.alpha) == alpha, "A container dimmed comment content")
            precondition(foreground.allSatisfy { $0.backgroundColor == .cyan && !$0.isHidden })
            precondition(title.text == "Comments" && text.text == "Обычный комментарий")
            precondition(avatar.image == images.0 && art.image == images.1)
            precondition(button.isEnabled && button.title(for:.normal) == "Reply")
        }
        func fill(_ view:UIView) -> CGFloat {
            view.backgroundColor?.resolvedColor(with:view.traitCollection).cgColor.alpha ?? 0
        }
        let sheet = Effect(), cell = Effect()
        var previous = Settings()
        for opacity in [old.opacity,0,1] {
            var options = Settings()
            options.opacity = opacity
            let change = HostChanges(from:previous,to:options)
            precondition(change.refreshes("discussion") && change.refreshes("commentCell") && change.refreshes("commentSection"))
            previous = options
            Model.shared.config = options
            sheet.discussionBackground(root,table:table,opacity:CGFloat(options.opacity))
            cell.comment(row)
            if opacity == 1 {
                precondition(planes.map(\.backgroundColor) == before)
            } else {
                precondition(abs(fill(root)-CGFloat(opacity)) < 0.01)
                precondition(planes.dropFirst().allSatisfy { fill($0) < 0.01 }, "Stacked background tints")
            }
            unchangedContent()
            cell.undo()
            sheet.undo()
            precondition(planes.map(\.backgroundColor) == before, "Comment backgrounds did not recover")
            unchangedContent()
        }
        // A panel can point to a table that is still in another visible
        // hierarchy. Leave even its header and background alone until mounted.
        let panel = CommentPanel()
        panel.listTableView = table
        let pending = UIView(frame:window.bounds)
        pending.backgroundColor = .white
        window.addSubview(pending)
        defer { pending.removeFromSuperview() }
        precondition(DisplayComment.table(panel,root) === table)
        precondition(DisplayComment.table(panel,pending) == nil)
        sheet.discussionBackground(pending,table:table,opacity:0.4)
        precondition(planes.map(\.backgroundColor) == before, "Detached table changed")
        sheet.undo()
        var delayed = Settings()
        delayed.opacity = 0.4
        Model.shared.config = delayed
        sheet.owner = panel
        sheet.discussion(panel,pending)
        precondition(abs(fill(pending)-0.4) < 0.01 && planes.map(\.backgroundColor) == before)
        pending.addSubview(root)
        precondition(DisplayComment.table(panel,pending) === table)
        withExtendedLifetime(panel) { cell.comment(row) }
        precondition(abs(fill(pending)-0.4) < 0.01, "Late list tinted the sheet twice")
        precondition(planes.allSatisfy { fill($0) < 0.01 }, "Late list kept an opaque background")
        unchangedContent()
        cell.undo()
        sheet.undo()
        precondition(pending.backgroundColor == .white && planes.map(\.backgroundColor) == before)
        // A cell can acquire a different fill from TikTok before a reuse
        // callback arrives. The cleanup must leave that update in place.
        cell.commentRow(row)
        row.contentView.backgroundColor = .magenta
        cell.undo()
        precondition(row.contentView.backgroundColor == .magenta)
        cell.commentRow(row)
        precondition(fill(row.contentView) == 0)
        cell.undo()
        precondition(row.contentView.backgroundColor == .magenta)
        unchangedContent()
        // A reusable section can also use the modern configuration API.
        // A new configuration assigned by the host belongs to the new row.
        let section = UITableViewHeaderFooterView(reuseIdentifier:"configured")
        section.automaticallyUpdatesBackgroundConfiguration = false
        var configuration = UIBackgroundConfiguration.clear()
        configuration.backgroundColor = .orange
        section.backgroundConfiguration = configuration
        sheet.commentSection(section)
        precondition(section.backgroundConfiguration?.backgroundColor == .clear)
        sheet.undo()
        precondition(section.backgroundConfiguration?.backgroundColor == .orange)
        sheet.commentSection(section)
        guard var resized = section.backgroundConfiguration else { fatalError("Missing header fill") }
        resized.cornerRadius = 13
        resized.backgroundInsets.leading = 7
        section.backgroundConfiguration = resized
        sheet.undo()
        precondition(section.backgroundConfiguration?.backgroundColor == .orange)
        precondition(section.backgroundConfiguration?.cornerRadius == 13 && section.backgroundConfiguration?.backgroundInsets.leading == 7)
        sheet.commentSection(section)
        configuration.backgroundColor = .purple
        section.backgroundConfiguration = configuration
        sheet.undo()
        precondition(section.backgroundConfiguration?.backgroundColor == .purple)
    }

    static func settings(_ window: UIWindow) async {
        let rows = Rows()
        defer { withExtendedLifetime(rows) {} }
        await checkRow(window,source:rows)
        checkCommentBackdrop(window,source:rows)
        await CommentLayoutChecks.run(window)
        FeedButtonChecks.run(window)
        TabLayoutChecks.run(window)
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
                precondition(hits.contains { $0.section == .media && $0.key == "videoQuality" })
            }
            for query in ["подложка","Background transparency"] {
                let expectedTitle = locale == .ru ? "Прозрачность фона":"Background transparency"
                precondition(SearchEntry.find(query).contains {
                    $0.section == .discussion && $0.key == "opacity" && $0.label.text == expectedTitle
                }, "Search did not reach the comment background slider")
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
            for (query,key) in [
                ("порядок и видимость","tabOrder"),("tab visibility","hiddenTabs"),
                ("своё скругление","shape"),("my account","myHandle"),
                ("точное время сообщений","exactTime"),("скачать голосовые","voiceNotes"),
                ("прочтение сообщений","read"),("три точки","videoButton"),
                ("скачать аудио","saveAudio"),("без водянок","videoQuality"),
                ("толщина шкалы","progressWidth"),("blacklist","blockedImages")
            ] {
                precondition(SearchEntry.find(query).contains { $0.key == key }, "Missing settings destination for " + query)
            }
            precondition(SearchEntry.find("faceid").contains { $0.flag == .lockChats })
            precondition(SearchEntry.find("cookie").contains { $0.section == .avatars && $0.key == "shape" })
            precondition(SearchEntry.find("скрыть все счётчики").first?.key == "allCounts")
            precondition(SearchEntry.find("верхние вкладки").contains { $0.section == .header && $0.key == "topTabs" })
            precondition(SearchEntry.find("bottom tabs").contains { $0.section == .dock && $0.key == "tabOrder" })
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
