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
    static func addresses(_ model: NSObject?) -> [String] {
        guard let model else { return [] }
        func urls(_ object: NSObject?) -> [String] {
            if let text = object as? String { return [text] }
            if let url = object as? URL { return [url.absoluteString] }
            guard let list = object as? NSArray else { return [] }
            return list.prefix(24).compactMap { ($0 as? String) ?? ($0 as? URL)?.absoluteString }
        }
        // URLList is untyped on 48.3.0. Photo slide models also return
        // NSURL directly. Never discard an entire list due to one NSNull.
        if model is NSString || model is NSURL || model is NSArray { return urls(model) }
        let primary = urls(obj(model,"URLList"))
        let origin = urls(obj(model,"originURLList"))
        let recommended = urls(obj(model,"recommendUrl"))
        // All three belong to the same rendition. Preserve an origin and
        // the recommended mirror even if the primary list already has four.
        let first = Array(primary.prefix(2)) + Array(origin.prefix(1)) + Array(recommended.prefix(1))
        return first + primary + origin + recommended
    }
    static func source(_ model: NSObject?,_ kind: MediaSource.Kind = .image) -> MediaSource? {
        MediaSource(addresses(model),kind:kind)
    }
    static func audioRestricted(_ post: NSObject) -> Bool {
        let muted = obj(obj(post,"status"),"videoMuteModel")
        return yes(post,"musicIsMuted") || yes(post,"musicIsMutedDueToCopyrightViolation") ||
            yes(muted,"isMute") || yes(muted,"isCopyrightViolation")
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

    // The audio command uses a download asset only to export its audio
    // track. It never writes the containing video to Photos or Files.
    private static func audioSources(_ post: NSObject,_ permission: PostPermission) -> [MediaSource] {
        guard permission.audio, !audioRestricted(post), let video = obj(post,"video") else { return [] }
        var fields = ["downloadURL","h264DownloadURL"]
        if permission.clean { fields.append("downloadNoWatermarkURL") }
        return fields.compactMap { source(obj(video,$0),.video) }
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
    private struct Picture {
        weak var photo: NSObject?
        weak var address: NSObject?
        let count: Int
        let index: Int
        let file: MediaSource
        let original: Bool

        @MainActor func current(in album: [NSObject]) -> Bool {
            guard album.count == count, album.indices.contains(index), let photo, album[index] === photo,
                  let address else { return false }
            return obj(photo,original ? "originPhotoURL":"userWatermarkedPhotoURL") === address
        }
    }
    private static func pictures(_ album: [NSObject],permission: PostPermission) -> [Picture] {
        guard permission.save else { return [] }
        return album.prefix(100).enumerated().compactMap { index,image in
            if permission.clean, let address = obj(image,"originPhotoURL"), let url = source(address) {
                return Picture(photo:image,address:address,count:album.count,index:index,file:url,original:true)
            }
            guard let address = obj(image,"userWatermarkedPhotoURL"), let url = source(address) else { return nil }
            return Picture(photo:image,address:address,count:album.count,index:index,file:url,original:false)
        }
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
    static func quickTitle(_ post: NSObject) -> String? {
        let policy = permission(post)
        guard policy.save else { return nil }
        let photos = photoList(post)
        if !photos.isEmpty {
            guard Model.shared.config[.saveImages], photos.count <= 100 else { return nil }
            return photos.count == 1 ? tr("Сохранить фото","Save photo"):tr("Сохранить всю карусель","Save full carousel")
        }
        guard policy.clean, !directFiles(post,permission:policy,firstOnly:true).options.isEmpty else { return nil }
        return tr("Сохранить видео без водяного знака","Save video without a watermark")
    }
    typealias Validity = @MainActor () -> Bool
    static func quick(_ post: NSObject,from view: UIView,stillCurrent: @escaping Validity) {
        let allowed = permission(post)
        guard allowed.save else { Notice.show(noPermission,in:view); return }
        let photos = photoList(post)
        if photos.isEmpty {
            saveDirect(post,in:view,size:Model.shared.config.videoSize ?? .source,stillCurrent:stillCurrent)
            return
        }
        let files = pictures(photos,permission:allowed)
        guard !files.isEmpty else { Notice.show(noPermission,in:view); return }
        guard Model.shared.config[.saveImages], files.count == photos.count else {
            Notice.show(tr("Удерживайте стрелку, чтобы выбрать доступное фото","Touch and hold the arrow to pick an available photo"),in:view)
            return
        }
        savePictures(files,post:post,in:view,stillCurrent:stillCurrent)
    }
    private static func savePictures(_ pictures: [Picture],post: NSObject,in view: UIView,
                                     stillCurrent: @escaping Validity) {
        let needsOriginal = pictures.contains(where:\.original)
        let valid: Validity = { [weak post] in
            guard let post, stillCurrent(), Model.shared.config[.saveImages] else { return false }
            let p = permission(post)
            guard p.save, !needsOriginal || p.clean else { return false }
            // Revalidate the chosen slides, not the carousel's live page.
            // Advancing the carousel must not silently change a selection.
            let album = photoList(post)
            return pictures.allSatisfy { $0.current(in:album) }
        }
        guard valid() else { Notice.show(noPermission,in:view); return }
        Transfer.start(pictures.map(\.file),from:view,stillCurrent:valid)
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
        let policy = permission(post)
        let album = photoList(post)
        let hasVideo = album.isEmpty && obj(post,"video") != nil && !yes(post,"isLive") && !yes(post,"isAds")
        guard hasVideo || c[.saveImages] || c[.saveAudio] else { return items }
        guard policy.save else { return [disabled(noPermission)] + items }
        let size = c.videoSize ?? .source
        var downloads = [UIMenuElement]()
        var includesAudio = false
        var includesVisuals = false
        func subtitle(_ item: UIAction,_ text: String?) -> UIAction {
            if #available(iOS 16.0,*) { item.subtitle = text }
            else if let text, !text.isEmpty { item.title += " · " + text }
            return item
        }
        if hasVideo {
            let available = directFiles(post,permission:policy)
            if !available.options.isEmpty {
                includesVisuals = true
                func video(_ target: VideoSize,_ title: String,_ symbol: String) -> UIAction {
                    let detail = available.detail(target)
                    let save = action(title,symbol) { current,view in
                        saveDirect(current,in:view,size:target,stillCurrent:stillCurrent)
                    }
                    return subtitle(save,title == detail ? nil:detail)
                }
                downloads.append(video(size,tr("Сохранить видео","Save video"),"arrow.down.circle.fill"))
                let options = VideoSize.allCases.map { target in
                    let item = video(target,target.title,"video")
                    item.state = target == size ? .on:.off
                    return item
                }
                downloads.append(UIMenu(title:tr("Выбрать качество","Choose quality"),
                                        image:UIImage(systemName:"slider.horizontal.3"),children:options))
            } else if policy.clean {
                downloads.append(disabled(noClean,icon:"video.slash"))
            } else {
                downloads.append(disabled(tr("Сохранение видео ограничено","Video saving is restricted")))
            }
        }
        if c[.saveAudio], !audioSources(post,policy).isEmpty {
            let destination: SaveTo = (c.saveTo ?? .photos) == .share ? .share:.files
            includesAudio = true
            let audio = action(tr("Аудиодорожка","Audio track"),"waveform") { current,view in
                let files = audioSources(current,permission(current))
                guard let video = obj(current,"video"), !files.isEmpty else {
                    Notice.show(noPermission,in:view)
                    return
                }
                let valid: Validity = { [weak current,weak video] in
                    guard let current, let video, stillCurrent(), Model.shared.config[.saveAudio],
                          obj(current,"video") === video else { return false }
                    return audioSources(current,permission(current)) == files
                }
                Transfer.start(files,from:view,audio:true,stillCurrent:valid)
            }
            downloads.append(subtitle(audio,"M4A · "+destination.title))
        }
        if c[.saveImages] {
            if !album.isEmpty {
                let current = currentPhoto(post,owner:owner,photos:album)
                let files = pictures(album,permission:policy)
                if !files.isEmpty { includesVisuals = true }
                func save(_ title: String,_ symbol: String,_ chosen: [Picture]) -> UIAction {
                    let numbers = chosen.map(\.index)
                    let original = chosen.map(\.original)
                    let item = action(title,symbol) { post,view in
                        let latest = pictures(photoList(post),permission:permission(post))
                        let byIndex = Dictionary(uniqueKeysWithValues:latest.map { ($0.index,$0) })
                        let selected = numbers.compactMap { byIndex[$0] }
                        guard selected.first?.count == chosen.first?.count, original == selected.map(\.original),
                              selected.map(\.file) == chosen.map(\.file) else {
                            Notice.show(tr("Фото изменились. Откройте меню ещё раз","Photos changed. Reopen the menu"),in:view)
                            return
                        }
                        savePictures(selected,post:post,in:view,stillCurrent:stillCurrent)
                    }
                    return subtitle(item,original.contains(false) ? tr("С отметкой автора","Includes creator attribution"):nil)
                }
                var actions: [UIMenuElement] = []
                if album.count > 1, let current, let file = files.first(where:{ $0.index == current }) {
                    let title = tr("Текущее фото (\(current+1)/\(album.count))","Current photo (\(current+1)/\(album.count))")
                    actions.append(save(title,"photo",[file]))
                }
                if album.count == files.count {
                    let count = files.count
                    let title = count == 1 ? tr("Фото","Photo"):tr("Вся карусель (\(count))","All photos (\(count))")
                    actions.append(save(title,count == 1 ? "photo":"photo.stack",files))
                }
                if album.count > 1, !files.isEmpty {
                    let singles = files.map { file in
                        let number = file.index+1
                        return save(tr("Фото \(number)","Photo \(number)"),file.index == current ? "photo.fill":"photo",[file])
                    }
                    actions.append(UIMenu(title:tr("Выбрать фото","Choose photo"),image:UIImage(systemName:"photo"),children:singles))
                }
                if album.count > 100 { actions.append(disabled(tr("Доступны первые 100 фото","First 100 photos available"),icon:"photo.stack")) }
                downloads.insert(contentsOf:actions,at:0)
            }
            func picture(_ title: String,_ symbol: String,_ resolve: @escaping @MainActor (NSObject) -> MediaSource?) {
                guard let file = resolve(post) else { return }
                includesVisuals = true
                downloads.append(action(title,symbol) { current,view in
                    let valid: Validity = { [weak current] in
                        guard let current, stillCurrent(), Model.shared.config[.saveImages], permission(current).save else { return false }
                        return resolve(current) == file
                    }
                    guard valid() else { Notice.show(noPermission,in:view); return }
                    Transfer.start([file],from:view,stillCurrent:valid)
                })
            }
            picture(tr("Обложка","Cover"),"photo") { current in
                let video = obj(current,"video")
                return source(obj(video,"originCover")) ?? source(obj(video,"coverURL")) ?? source(obj(current,"coverUrl"))
            }
            picture(tr("Аватар автора","Creator avatar"),"person.crop.circle",postAvatar)
        }
        if downloads.isEmpty { downloads.append(disabled(tr("Нет доступных файлов выбранного типа","No matching files available"))) }
        var target = c.saveTo ?? .photos
        if includesAudio && !includesVisuals && target == .photos { target = .files }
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
