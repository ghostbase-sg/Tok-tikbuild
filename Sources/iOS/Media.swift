import UIKit
import SafariServices

extension VideoSize {
    var title: String {
        switch self {
        case .source: return tr("Исходный размер","Original size")
        case .hd1080: return tr("До 1080p","Up to 1080p")
        case .hd720: return tr("До 720p","Up to 720p")
        }
    }
}
extension VideoCopy {
    var title: String {
        switch self {
        case .best: return tr("Лучшая доступная","Best available")
        case .clean: return tr("Только без водяного знака","No watermark only")
        case .standard: return tr("Обычная копия","Standard copy")
        }
    }
}
extension SaveTo {
    var title: String {
        switch self {
        case .photos: return tr("Фото","Photos")
        case .files: return tr("Файлы","Files")
        case .share: return tr("Поделиться","Share")
        }
    }
    var icon: String {
        switch self {
        case .photos: return "photo.on.rectangle"
        case .files: return "folder"
        case .share: return "square.and.arrow.up"
        }
    }
}

@MainActor
enum Media {
    static func source(_ model: NSObject?,_ kind: MediaSource.Kind = .image) -> MediaSource? {
        guard let model else { return nil }
        func urls(_ object: NSObject?) -> [String] {
            if let text = object as? String { return [text] }
            if let url = object as? URL { return [url.absoluteString] }
            guard let list = object as? NSArray else { return [] }
            return list.prefix(24).compactMap { ($0 as? String) ?? ($0 as? URL)?.absoluteString }
        }
        // URLList is untyped on 48.3.0. Photo slide models also return
        // NSURL directly. Never discard an entire list due to one NSNull.
        if model is NSString || model is NSURL || model is NSArray { return MediaSource(urls(model),kind:kind) }
        let primary = urls(obj(model,"URLList"))
        let origin = urls(obj(model,"originURLList"))
        let recommended = urls(obj(model,"recommendUrl"))
        // All three belong to the same rendition. Preserve an origin and
        // the recommended mirror even if the primary list already has four.
        return MediaSource(Array(primary.prefix(2)) + Array(origin.prefix(1)) + Array(recommended.prefix(1))
                           + primary + origin,kind:kind)
    }
    static func permission(_ post: NSObject) -> PostPermission {
        let control = obj(post,"videoControl")
        return PostPermission(allow:number(control,"allowDownload")?.boolValue,
            restriction:number(control,"preventDownloadType")?.intValue,
            blocked:yes(post,"disableDownload") || yes(post,"preventDownload") || yes(post,"isAds") || yes(post,"isLive"),
            clean:number(post,"allowDownloadWithoutWatermark")?.boolValue,
            creatorMark:number(post,"shouldAddCreatorTTSWatermarkWhenDownloading")?.boolValue,
            audio:number(control,"allowMusic")?.boolValue)
    }

    private static func videos(_ post: NSObject,_ permission: PostPermission) -> VideoRenditions {
        let video = obj(post,"video")
        // Only download assets explicitly exposed as such by the post. Never
        // substitute a streaming URL, modify a watermark, or rewrite a URL.
        return VideoRenditions(permission:permission,
            clean:permission.clean ? source(obj(video,"downloadNoWatermarkURL"),.video):nil,
            standard:source(obj(video,"downloadURL"),.video),
            h264:source(obj(video,"h264DownloadURL"),.video))
    }
    private static func photoList(_ post: NSObject) -> [NSObject] {
        let album = obj(obj(post,"photoAlbum"),"photos") as? [NSObject] ?? []
        if !album.isEmpty { return album }
        // Some video cards carry unrelated UI images. They must not replace
        // the video export menu or become a photo download by accident.
        guard let images = obj(post,"images") as? [NSObject],
              images.allSatisfy({ matches($0,"AWEPhotoAlbumPhoto") }) else { return [] }
        return images
    }
    // Read the carousel position when the menu opens. A delayed menu action
    // then saves exactly the numbered photo offered to the user.
    private static func currentPhoto(_ post: NSObject,owner: NSObject?,photos: [NSObject]) -> Int? {
        guard photos.count > 1, let album = obj(post,"photoAlbum") else { return nil }
        if obj(owner,"model") === post,
           let controller = obj(owner,"activePhotoAlbumController") ?? obj(owner,"cachedPhotoAlbumController"),
           matches(controller,"AWEPlayPhotoAlbumViewController"),
           obj(controller,"model") === post,
           (controller as? UIViewController)?.viewIfLoaded?.displayed == true,
           let index = number(controller,"currentIndex")?.intValue, photos.indices.contains(index) { return index }
        guard let index = number(album,"currentIndex")?.intValue, photos.indices.contains(index) else { return nil }
        return index
    }
    private static func photo(_ image: NSObject,clean: Bool) -> MediaSource? {
        if clean { return source(obj(image,"originPhotoURL")) }
        return source(obj(image,"userWatermarkedPhotoURL"))
    }
    private static func avatar(_ user: NSObject?) -> MediaSource? {
        for name in ["avatarLarger","avatarMedium","avatar300","avatarThumb"] {
            if let file = source(obj(user,name)) { return file }
        }
        return nil
    }
    static func profileAvatar(_ user: NSObject?,own: Bool) -> MediaSource? {
        guard own || (!yes(user,"isPrivateAccount") && !yes(user,"preventDownload") && yes(user,"authorizedToDownload")) else { return nil }
        return avatar(user)
    }
    private static func postAvatar(_ post: NSObject) -> MediaSource? {
        guard let user = obj(post,"author") else { return nil }
        let me = TabLayout.me
        return profileAvatar(user,own:me != nil && string(user,"userID") == me)
    }
    static func disabled(_ text: String,icon: String = "lock") -> UIAction {
        UIAction(title:text,image:UIImage(systemName:icon),attributes:.disabled) { _ in }
    }
    static var noPermission: String { tr("Автор ограничил загрузку или файл недоступен","Downloads are restricted or unavailable") }
    static var noClean: String { tr("Копия без водяного знака недоступна","No watermark-free copy available") }
    private static func unavailableClean(_ permission: PostPermission) -> UIAction {
        guard #available(iOS 16.0,*) else { return disabled(noClean) }
        let item = disabled(tr("Без водяного знака","No watermark"),icon:permission.clean ? "doc.badge.ellipsis":"lock")
        item.subtitle = permission.clean ?
            tr("Нет доступной ссылки на эту копию","No download link for this copy"):
            tr("Нет разрешения на такую копию","This copy isn’t permitted")
        return item
    }
    static func quickTitle(_ post: NSObject) -> String? {
        let c = Model.shared.config
        guard c[.quickSave], c[.saveMedia] || c[.saveImages] else { return nil }
        let policy = permission(post)
        // A strict preference must never silently become a standard copy.
        // Let the first tap open the menu to explain the missing permission.
        guard policy.save, c.videoCopy != .clean || policy.clean else { return nil }
        let photos = photoList(post)
        if !photos.isEmpty {
            guard c[.saveImages], photos.count <= 100 else { return nil }
            return photos.count == 1 ? tr("Сохранить фото","Save photo"):tr("Сохранить всю карусель","Save full carousel")
        }
        // A non-nil download model can contain an empty or unusable URL
        // list. In that case the first tap should open the explanatory menu.
        guard c[.saveMedia], let video = obj(post,"video") else { return nil }
        if c.videoCopy == .clean, source(obj(video,"downloadNoWatermarkURL"),.video) == nil {
            guard publicVideo(post,permission:policy) != nil else { return nil }
            return tr("Искать копию без знака через DrummerDuck","Look for a watermark-free copy with DrummerDuck")
        }
        return c.videoCopy == .clean ? tr("Сохранить видео без водяного знака","Save video without a watermark"):
            tr("Сохранить видео","Save video")
    }
    typealias Validity = @MainActor () -> Bool
    static func quick(_ post: NSObject,from view: UIView,stillCurrent: @escaping Validity) {
        let p = permission(post)
        let c = Model.shared.config
        guard p.save else { Notice.show(noPermission,in:view); return }
        let photos = photoList(post)
        if c[.saveImages], !photos.isEmpty {
            let wants = c.videoCopy ?? .best
            let originals = p.clean && wants != .standard && photos.count <= 100 ?
                photos.compactMap { photo($0,clean:true) }:[]
            if originals.count == photos.count { Transfer.start(originals,from:view,clean:true,stillCurrent:stillCurrent); return }
            if wants == .clean { Notice.show(noClean,in:view); return }
            let standard = photos.prefix(100).compactMap { photo($0,clean:false) }
            guard standard.count == photos.count else { Notice.show(noPermission,in:view); return }
            Transfer.start(standard,from:view,clean:false,stillCurrent:stillCurrent)
        } else if c[.saveMedia], photos.isEmpty {
            let option = c.videoCopy ?? .best
            let copies = videos(post,p)
            if option != .standard, p.clean, copies.clean != nil || publicVideo(post,permission:p) != nil {
                saveVideo(post,from:view,files:copies.clean.map { [$0] } ?? [],size:c.videoSize ?? .source,
                          stillCurrent:stillCurrent)
                return
            }
            guard let choice = copies.select(option) else {
                Notice.show(option == .clean ? noClean:noPermission,in:view)
                return
            }
            Transfer.start([choice.file],from:view,size:c.videoSize ?? .source,clean:choice.clean,stillCurrent:stillCurrent)
        } else { Notice.show(tr("Удерживайте кнопку для выбора файла","Hold the button to choose a file"),in:view) }
    }
    typealias Action = (String,String,@escaping (NSObject,UIView) -> Void) -> UIAction

    private static func cleanLink(for post: NSObject) -> URL? {
        guard !yes(post,"disableShare") else { return nil }
        let expected = string(post,"itemID")
        var fallback: URL?
        // Different spellings on 48.3.0. Use only public URLs supplied by
        // the post. Never resolve a short link with a background request.
        for raw in [string(post,"shareURL"),string(obj(post,"shareInfo"),"shareUrl")] {
            guard let raw, let url = CleanLink.make(raw) else { continue }
            let parts = url.path.split(separator:"/")
            guard let last = parts.last else { continue }
            let page = last.hasSuffix(".html") ? last.dropLast(5):last
            if parts.count >= 2, ["video","photo","v","story"].contains(parts[parts.count-2].lowercased()),
               !page.isEmpty, page.allSatisfy(\.isNumber), let expected {
                guard page == expected else { continue }
                return url
            }
            if fallback == nil { fallback = url }
        }
        return fallback
    }

    private static func presentLink(_ link: URL,post: NSObject,from view: UIView,
                                    shareLink: Bool,stillCurrent: @escaping Validity) {
        // An in-flight context-menu dismissal can temporarily prevent another
        // presentation. Recheck the exact post and its sharing policy after it.
        Task { @MainActor [weak post,weak view] in
            await Task.yield()
            guard let window = view?.window, stillCurrent() else { return }
            let presenter = await Transfer.presenter(in:window)
            guard let post, let view, stillCurrent(), Model.shared.config[.links] else { return }
            guard let vc = presenter, cleanLink(for:post) == link else {
                Notice.show(tr("Ссылка сейчас недоступна","The link is unavailable right now"),in:view)
                return
            }
            let shown: Bool
            if shareLink { shown = share([link],from:view) }
            else {
                let browser = SFSafariViewController(url:link)
                vc.present(browser,animated:true)
                shown = browser.presentingViewController != nil
            }
            if !shown { Notice.show(tr("Не удалось открыть ссылку","Couldn’t open the link"),in:view) }
        }
    }

    static func actions(_ post: NSObject,owner: NSObject?,stillCurrent: @escaping Validity,_ action: Action) -> [UIMenuElement] {
        let c = Model.shared.config
        var items: [UIMenuElement] = []
        if c[.copyCaption], let caption = string(post,"descriptionString"), !caption.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            items.append(action(tr("Скопировать описание","Copy caption"),"doc.on.doc") { _,view in
                UIPasteboard.general.string = caption
                Notice.show(tr("Описание скопировано","Caption copied"),in:view)
            })
        }
        if c[.links], let link = cleanLink(for:post) {
            let copy = action(tr("Скопировать чистую ссылку","Copy clean link"),"link") { current,view in
                guard cleanLink(for:current) == link else { return }
                UIPasteboard.general.string = link.absoluteString
                Notice.show(tr("Ссылка скопирована","Link copied"),in:view)
            }
            let open = action(tr("Открыть в Safari","Open in Safari"),"safari") { current,view in
                presentLink(link,post:current,from:view,shareLink:false,stillCurrent:stillCurrent)
            }
            let send = action(tr("Поделиться чистой ссылкой","Share clean link"),"square.and.arrow.up") { current,view in
                presentLink(link,post:current,from:view,shareLink:true,stillCurrent:stillCurrent)
            }
            items.append(UIMenu(options:.displayInline,children:[copy,send,open]))
        }
        guard c.hasMedia else { return items }
        let policy = permission(post)
        guard policy.save else { return [disabled(noPermission)] + items }
        let choice = c.videoCopy ?? .best
        let size = c.videoSize ?? .source
        var downloads = [UIMenuElement]()
        var includesAudio = false
        func save(_ title: String,_ icon: String,_ files: [MediaSource],clean: Bool? = nil,
                  audio: Bool = false,size: VideoSize = .source,subtitle: String? = nil) -> UIAction {
            let item = action(title,icon) { current,view in
                let allowed = permission(current)
                guard allowed.save, clean != true || allowed.clean, !audio || allowed.audio else {
                    Notice.show(noPermission,in:view); return
                }
                if clean == true, !audio, files.first?.kind == .video || files.isEmpty {
                    // Menu construction can precede a URL refresh. Resolve
                    // the current clean file again on the initiating tap.
                    let fresh = videos(current,allowed).clean
                    saveVideo(current,from:view,files:fresh.map { [$0] } ?? [],size:size,stillCurrent:stillCurrent)
                } else {
                    Transfer.start(files,from:view,size:size,audio:audio,clean:clean,stillCurrent:stillCurrent)
                }
            }
            if #available(iOS 16.0,*) { item.subtitle = subtitle }
            else if let subtitle { item.title = title+" · "+subtitle }
            return item
        }
        let album = photoList(post)
        let copies = videos(post,policy)
        if c[.saveMedia], album.isEmpty {
            let reserveOnly = copies.clean == nil && publicVideo(post,permission:policy) != nil
            var quality = [UIMenuElement]()
            var choices: [(MediaSource?,Bool,String,String,Bool)] = [
                (copies.clean,true,tr("Без водяного знака","No watermark"),"arrow.down.circle.fill",true),
                (copies.standard,false,tr("Обычная копия","Standard copy"),"arrow.down.circle",true),
                (copies.h264,false,"H.264","film",false)
            ]
            if choice == .standard { choices.swapAt(0,1) }
            for (file,clean,title,icon,direct) in choices {
                guard file != nil || (clean && reserveOnly) else { continue }
                let source = file.map { [$0] } ?? []
                let detail = clean && reserveOnly ? "DrummerDuck · " + size.title:size.title
                // A download can have the same mirror list as the H.264
                // variant. Use the role, not URL equality, for direct actions.
                if direct {
                    downloads.append(save(title,icon,source,clean:clean,size:size,subtitle:detail))
                }
                let more = VideoSize.allCases.map {
                    save($0.title,$0 == size ? "checkmark.circle":"arrow.down",source,clean:clean,size:$0,
                         subtitle:clean && reserveOnly ? "DrummerDuck":nil)
                }
                quality.append(UIMenu(title:title,image:UIImage(systemName:icon),children:more))
            }
            if copies.clean == nil && !reserveOnly {
                downloads.insert(unavailableClean(policy),at:choice == .clean ? 0:downloads.count)
            }
            if copies.standard == nil && copies.clean == nil && !reserveOnly {
                downloads.append(disabled(tr("Нет готового видео для скачивания","No video file available for download"),icon:"video.slash"))
            }
            if !quality.isEmpty {
                let items = quality.count == 1 ? (quality.first as? UIMenu)?.children ?? quality:quality
                downloads.append(UIMenu(title:tr("Выбрать качество","Choose quality"),image:UIImage(systemName:"slider.horizontal.3"),children:items))
            }
        }
        if c[.saveAudio], copies.canExportAudio, let selected = copies.select(choice) ?? copies.select(.best) {
            let destination: SaveTo = (c.saveTo ?? .photos) == .share ? .share:.files
            includesAudio = true
            downloads.append(save(tr("Аудиодорожка","Audio track"),"waveform",[selected.file],clean:selected.clean,
                                  audio:true,subtitle:"M4A · "+destination.title))
        }
        if c[.saveImages] {
            if !album.isEmpty {
                var photos: [UIMenuElement] = []
                let current = currentPhoto(post,owner:owner,photos:album)
                var offeredCurrent = false
                var offeredClean = false
                for clean in (choice == .standard ? [false,true]:[true,false]) where !clean || policy.clean {
                    let sources = album.prefix(100).enumerated().compactMap { i,item -> (Int,MediaSource)? in
                        guard let file = photo(item,clean:clean) else { return nil }
                        return (i+1,file)
                    }
                    guard !sources.isEmpty else { continue }
                    if clean { offeredClean = true }
                    let name = clean ? tr("Без водяного знака","No watermark"):tr("Обычная копия","Standard copy")
                    if !offeredCurrent, let current, let file = sources.first(where:{ $0.0 == current+1 })?.1 {
                        let number = current+1
                        let title = tr("Текущее фото (\(number)/\(album.count))","Current photo (\(number)/\(album.count))")
                        photos.insert(save(title,"photo",[file],clean:clean,subtitle:name),at:0)
                        offeredCurrent = true
                    }
                    if album.count == sources.count {
                        let count = sources.count
                        let label = count == 1 ? tr("Фото","Photo"):tr("Вся карусель (\(count))","All photos (\(count))")
                        photos.append(save(label,"photo.stack",sources.map(\.1),clean:clean,subtitle:name))
                    }
                    if album.count > 1 {
                        let singles = sources.map { i,file in
                            save(tr("Фото \(i)","Photo \(i)"),i-1 == current ? "photo.fill":"photo",[file],clean:clean,
                                 subtitle:i-1 == current ? tr("На экране","On screen"):nil)
                        }
                        let menu = UIMenu(title:tr("Выбрать фото","Choose photo"),image:UIImage(systemName:"photo"),children:singles)
                        menu.subtitle = name
                        photos.append(menu)
                    }
                }
                if choice == .clean && !offeredClean { photos.append(unavailableClean(policy)) }
                if album.count > 100 { photos.append(disabled(tr("За раз можно сохранить до 100 фото","Up to 100 photos at a time"),icon:"photo.stack")) }
                downloads.insert(contentsOf:photos,at:0)
            }
            let video = obj(post,"video")
            if let cover = source(obj(video,"originCover")) ?? source(obj(video,"coverURL")) ?? source(obj(post,"coverUrl")) {
                downloads.append(save(tr("Обложка","Cover"),"photo",[cover]))
            }
            if postAvatar(post) != nil {
                downloads.append(action(tr("Аватар автора","Creator avatar"),"person.crop.circle") { current,view in
                    guard permission(current).save, let picture = postAvatar(current) else { Notice.show(noPermission,in:view); return }
                    Transfer.start([picture],from:view,stillCurrent:stillCurrent)
                })
            }
        }
        if downloads.isEmpty { downloads.append(disabled(tr("Нет доступных файлов выбранного типа","No matching files available"))) }
        var target = c.saveTo ?? .photos
        if includesAudio && downloads.count == 1 && target == .photos { target = .files }
        let section = UIMenu(title:tr("Сохранить","Save")+" · "+target.title,options:.displayInline,children:downloads)
        return [section] + items
    }
    private(set) static weak var sharing: UIActivityViewController?
    @discardableResult
    static func share(_ items:[Any],from view:UIView,completion:(() -> Void)? = nil) -> Bool {
        guard sharing?.presentingViewController == nil, let vc = Host.instance.top,
              !(vc is UIAlertController || vc is UIActivityViewController), view.displayed,
              vc.viewIfLoaded?.window === view.window, !vc.isBeingDismissed, !vc.isBeingPresented else { return false }
        let sheet = UIActivityViewController(activityItems:items,applicationActivities:nil)
        let anchor = view.subviews.first { $0.accessibilityIdentifier == "sg.ghostbase.jerktok.postTools" && $0.displayed } ?? view
        sheet.popoverPresentationController?.sourceView = anchor
        sheet.popoverPresentationController?.sourceRect = CGRect(x:anchor.bounds.midX,y:anchor.bounds.midY,width:1,height:1)
        sheet.completionWithItemsHandler = { [weak window = view.window] _,_,_,error in
            DispatchQueue.main.async {
                completion?()
                if error != nil { Transfer.report(tr("Не удалось поделиться","Couldn’t share"),in:window) }
            }
        }
        vc.present(sheet,animated:true)
        guard sheet.presentingViewController != nil else { return false }
        sharing = sheet
        return true
    }
}
