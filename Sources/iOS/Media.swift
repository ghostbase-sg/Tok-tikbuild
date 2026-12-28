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
        if let string = model as? String { return MediaSource([string],kind:kind) }
        let urls = (model as? [String]) ?? (obj(model,"URLList") as? [String]) ?? []
        let origin = obj(model,"originURLList") as? [String] ?? []
        return MediaSource(urls + origin,kind:kind)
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
        return album.isEmpty ? (obj(post,"images") as? [NSObject] ?? []):album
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
        guard own || (!yes(user,"isPrivateAccount") && yes(user,"authorizedToDownload")) else { return nil }
        return avatar(user)
    }
    static func disabled(_ text: String,icon: String = "lock") -> UIAction {
        UIAction(title:text,image:UIImage(systemName:icon),attributes:.disabled) { _ in }
    }
    static var noPermission: String { tr("Автор ограничил загрузку или файл недоступен","Downloads are restricted or unavailable") }
    static var noClean: String { tr("Копия без водяного знака недоступна","No watermark-free copy available") }
    static func quick(_ post: NSObject,from view: UIView) {
        let p = permission(post)
        let c = Model.shared.config
        guard p.save else { Notice.show(noPermission,in:view); return }
        let photos = photoList(post)
        if c[.saveImages], !photos.isEmpty {
            let wants = c.videoCopy ?? .best
            let originals = p.clean && wants != .standard && photos.count <= 100 ?
                photos.compactMap { photo($0,clean:true) }:[]
            if originals.count == photos.count { Transfer.start(originals,from:view,clean:true); return }
            if wants == .clean { Notice.show(noClean,in:view); return }
            let standard = photos.prefix(100).compactMap { photo($0,clean:false) }
            guard standard.count == photos.count else { Notice.show(noPermission,in:view); return }
            Transfer.start(standard,from:view,clean:false)
        } else if c[.saveMedia] {
            let option = c.videoCopy ?? .best
            guard let choice = videos(post,p).select(option) else {
                Notice.show(option == .clean ? noClean:noPermission,in:view)
                return
            }
            Transfer.start([choice.file],from:view,size:c.videoSize ?? .source,clean:choice.clean)
        } else { Notice.show(tr("Удерживайте кнопку для выбора файла","Hold the button to choose a file"),in:view) }
    }
    typealias Action = (String,String,@escaping (NSObject,UIView) -> Void) -> UIAction

    static func actions(_ post: NSObject,_ action: Action) -> [UIMenuElement] {
        let c = Model.shared.config
        var items: [UIMenuElement] = []
        if c[.copyCaption], let caption = string(post,"descriptionString"), !caption.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            items.append(action(tr("Скопировать описание","Copy caption"),"doc.on.doc") { _,view in
                UIPasteboard.general.string = caption
                Notice.show(tr("Описание скопировано","Caption copied"),in:view)
            })
        }
        if c[.links], let link = string(post,"shareURL").flatMap(CleanLink.make) {
            items.append(action(tr("Скопировать чистую ссылку","Copy clean link"),"link") { _,view in
                UIPasteboard.general.string = link.absoluteString
                Notice.show(tr("Ссылка скопирована","Link copied"),in:view)
            })
            items.append(action(tr("Открыть в Safari","Open in Safari"),"safari") { _,_ in
                Host.instance.top?.present(SFSafariViewController(url:link),animated:true)
            })
            items.append(action(tr("Поделиться чистой ссылкой","Share clean link"),"square.and.arrow.up") { _,view in
                share([link],from:view)
            })
        }
        guard c.hasMedia else { return items }
        let policy = permission(post)
        guard policy.save else { return [disabled(noPermission)] + items }
        let choice = c.videoCopy ?? .best
        let size = c.videoSize ?? .source
        var downloads = [UIMenuElement]()
        func save(_ title: String,_ icon: String,_ files: [MediaSource],clean: Bool? = nil,
                  audio: Bool = false,size: VideoSize = .source) -> UIAction {
            action(title,icon) { current,view in
                let allowed = permission(current)
                guard allowed.save, clean != true || allowed.clean, !audio || allowed.audio else {
                    Notice.show(noPermission,in:view); return
                }
                Transfer.start(files,from:view,size:size,audio:audio,clean:clean)
            }
        }
        let album = photoList(post)
        let copies = videos(post,policy)
        if c[.saveMedia], album.isEmpty {
            var quality = [UIMenuElement]()
            let choices: [(MediaSource?,Bool,String,String)] = [
                (copies.clean,true,tr("Без водяного знака","No watermark"),"arrow.down.circle.fill"),
                (copies.standard,false,tr("Обычная копия","Standard copy"),"arrow.down.circle"),
                (copies.h264,false,"H.264","film")
            ]
            for (file,clean,title,icon) in choices {
                guard let file else { continue }
                if file != copies.h264 {
                    downloads.append(save(title,icon,[file],clean:clean,size:size))
                }
                let more = VideoSize.allCases.map { save($0.title,"arrow.down", [file],clean:clean,size:$0) }
                quality.append(UIMenu(title:title,image:UIImage(systemName:icon),children:more))
            }
            if copies.clean == nil && copies.standard != nil { downloads.append(disabled(noClean)) }
            if !quality.isEmpty {
                downloads.append(UIMenu(title:tr("Выбрать качество","Choose quality"),image:UIImage(systemName:"slider.horizontal.3"),children:quality))
            }
        }
        if c[.saveAudio], copies.canExportAudio, let selected = copies.select(choice) {
            downloads.append(save(tr("Аудиодорожка · M4A","Audio track · M4A"),"waveform",[selected.file],clean:selected.clean,audio:true))
        }
        if c[.saveImages] {
            if !album.isEmpty {
                var photos: [UIMenuElement] = []
                for clean in [true,false] where !clean || policy.clean {
                    let sources = album.prefix(100).enumerated().compactMap { i,item -> (Int,MediaSource)? in
                        guard let file = photo(item,clean:clean) else { return nil }
                        return (i+1,file)
                    }
                    guard !sources.isEmpty else { continue }
                    let name = clean ? tr("Без водяного знака","No watermark"):tr("Обычная копия","Standard copy")
                    if album.count == sources.count {
                        let count = sources.count
                        let label = count == 1 ? tr("Фото","Photo"):tr("Вся карусель (\(count))","All photos (\(count))")
                        photos.append(save(label+" · "+name,"photo.stack",sources.map(\.1),clean:clean))
                    }
                    if album.count > 1 {
                        let singles = sources.map { i,file in save(tr("Фото \(i)","Photo \(i)"),"photo",[file],clean:clean) }
                        photos.append(UIMenu(title:tr("Выбрать фото","Choose photo")+" · "+name,image:UIImage(systemName:"photo"),children:singles))
                    }
                }
                downloads.insert(contentsOf:photos,at:0)
            }
            let video = obj(post,"video")
            if let cover = source(obj(video,"originCover")) ?? source(obj(video,"coverURL")) {
                downloads.append(save(tr("Обложка","Cover"),"photo",[cover]))
            }
            if let picture = avatar(obj(post,"author")) {
                downloads.append(save(tr("Аватар автора","Creator avatar"),"person.crop.circle",[picture]))
            }
        }
        if downloads.isEmpty { downloads.append(disabled(tr("Нет доступных файлов выбранного типа","No matching files available"))) }
        let target = c.saveTo ?? .photos
        let section = UIMenu(title:tr("Сохранить","Save")+" · "+target.title,options:.displayInline,children:downloads)
        return [section] + items
    }
    @discardableResult
    static func share(_ items:[Any],from view:UIView,completion:(() -> Void)? = nil) -> Bool {
        guard let vc = Host.instance.top, !(vc is UIAlertController), view.displayed, !vc.isBeingDismissed else { return false }
        let sheet = UIActivityViewController(activityItems:items,applicationActivities:nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x:view.bounds.midX,y:view.bounds.midY,width:1,height:1)
        sheet.completionWithItemsHandler = { _,_,_,_ in completion?() }
        vc.present(sheet,animated:true)
        return true
    }
}
