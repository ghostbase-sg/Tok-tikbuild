import UIKit
import CryptoKit

/// One attachment in the visible comment. Keep a stable local identifier for
/// changing CDN URLs. Never put URLs, captions or original images in settings.
@MainActor
struct DiscussionAttachment {
    weak var box: UIView?
    let title: String
    let icon: String
    let key: String?
    let image: UIImage?
    let source: MediaSource?
    // TikTok can update a comment's attachments in place. The outer cell and
    // its commentModel alone are insufficient to identify a thumbnail.
    fileprivate struct Reference {
        enum Slot { case sticker, album(Int), detail, preview }
        let slot: Slot
        weak var item: NSObject?

        @MainActor
        func file(still: Bool = false) -> MediaSource? {
            switch slot {
            case .album,.detail: return photoSource(item)
            case .preview: return nil
            case .sticker:
                if !still, let animated = stickerSource(item,field:"animatedUrl") { return animated }
                return stickerSource(item,field:"staticUrl")
            }
        }

        @MainActor
        func matches(_ comment: NSObject,cell: UIView,box: UIView) -> Bool {
            guard let item, box.isDescendant(of:cell), box.displayed,
                  obj(cell,"commentModel") === comment, !yes(comment,"commentFolded") else { return false }
            switch slot {
            case .sticker:
                return obj(comment,"stickerData") === item &&
                    loaded(cell,"ttk_loadedStickerPreview","stickerPreview") === box
            case .album(let index):
                guard let list = obj(comment,"imageList") as? NSArray, index < list.count,
                      (list[index] as? NSObject) === item else { return false }
                if let panel = loaded(cell,"ttk_loadedMultiPhotoPanelView","multiPhotoPanelView") {
                    if let thumb = JTCommentThumbnail(panel,index) { return thumb === box }
                    if list.count == 1, panel === box { return true }
                }
                guard let preview = singlePhoto(in:cell,comment:comment), preview.box === box else { return false }
                return samePhoto(item,preview.data) || (preview.data == nil && list.count == 1)
            case .detail:
                guard let preview = singlePhoto(in:cell,comment:comment) else { return false }
                return preview.data === item && preview.box === box
            case .preview:
                return preview(box) === item
            }
        }
    }
    fileprivate let reference: Reference

    // On 483034 this is an optional NSNumber. Unknown and absent values
    // must not be interpreted as permission to save even a local preview.
    static func canSave(_ comment: NSObject?) -> Bool {
        number(comment,"allowDownloadPhoto")?.doubleValue == 1 && !yes(comment,"commentFolded")
    }

    static func photoSource(_ model: NSObject?) -> MediaSource? {
        guard matches(model,"AWECommentImageData") else { return nil }
        return Media.source(obj(model,"originUrl")) ?? Media.source(obj(model,"cropUrl"))
    }

    // A single-photo preview can hold a second copy of its image model.
    // Accept a matching identity or a matching file, never just the row.
    private static func samePhoto(_ model: NSObject,_ other: NSObject?) -> Bool {
        guard let other else { return false }
        if model === other { return true }
        if let a = mediaKey(obj(model,"originUrl")) ?? mediaKey(obj(model,"cropUrl")),
           let b = mediaKey(obj(other,"originUrl")) ?? mediaKey(obj(other,"cropUrl")) { return a == b }
        guard let file = photoSource(model) else { return false }
        return photoSource(other) == file
    }

    static func hiddenPhoto(_ model: NSObject) -> Bool {
        guard Model.shared.config[.blockMedia], !Model.shared.rules.blockedArt.isEmpty,
              let key = mediaKey(obj(model,"originUrl")) ?? mediaKey(obj(model,"cropUrl")) else { return false }
        return Model.shared.rules.blockedArt.contains(key)
    }

    private static let imageKeys = NSMapTable<UIImage,NSString>(keyOptions:[.weakMemory,.objectPointerPersonality],
                                                              valueOptions:.strongMemory)
    private static func pixelKey(_ image: UIImage?) -> String? {
        guard let image, image.size.width > 1, image.size.height > 1 else { return nil }
        if let key = imageKeys.object(forKey:image) { return key as String }
        guard let key = Visible.imageID(image) else { return nil }
        imageKeys.setObject(key as NSString,forKey:image)
        return key
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    private static func preview(_ box: UIView?) -> UIImage? {
        guard let box, box.displayed else { return nil }
        let failed = obj(box,"failedImage") as? UIImage
        let retry = obj(box,"retryView") as? UIView
        return Visible.nodes(box,budget:32).compactMap { $0 as? UIImageView }
            .filter {
                $0 !== retry && $0.bounds.width >= 28 && $0.bounds.height >= 28 && $0.image != nil &&
                $0.image?.isSymbolImage != true && $0.image !== failed
            }
            .max(by:{ $0.bounds.width*$0.bounds.height < $1.bounds.width*$1.bounds.height })?.image
    }

    // These accessors return only already-materialized previews on 483034.
    // Reading all three ordinary properties can construct unrelated views.
    private static func loaded(_ cell: UIView,_ property: String,_ fallback: String) -> UIView? {
        let key = cell.responds(to:NSSelectorFromString(property)) ? property:fallback
        guard let box = obj(cell,key) as? UIView, box.isDescendant(of:cell), box.displayed else { return nil }
        return box
    }

    private static func singlePhoto(in cell: UIView,comment: NSObject) -> (box:UIView,data:NSObject?)? {
        guard let box = loaded(cell,"ttk_loadedPhotoPreview","photoPreview") else { return nil }
        let vm = obj(box,"vm")
        if let model = obj(vm,"model"), model !== comment {
            guard let id = string(comment,"commentID"), id != "0", id == string(model,"commentID"),
                  canSave(model) == canSave(comment) else { return nil }
        }
        let image = obj(vm,"imageData")
        return (box,matches(image,"AWECommentImageData") ? image:nil)
    }

    static func hasPhotoPreview(in cell: UIView,comment: NSObject) -> Bool {
        singlePhoto(in:cell,comment:comment)?.data != nil
    }
    private static func mediaKey(_ item: NSObject?) -> String? {
        for field in ["URI","URLKey"] {
            if let value = string(item,field), !value.isEmpty, value != "0", value.utf8.count <= 1024 {
                return "p-"+digest("photo|" + value)
            }
        }
        return nil
    }
    private static func stickerSource(_ data: NSObject?,field: String) -> MediaSource? {
        guard let sizes = obj(data,field) else { return nil }
        for key in ["highResolutionURL","midResolutionURL","lowResolutionURL"] {
            if let file = Media.source(obj(sizes,key)) { return file }
        }
        return nil
    }
    static func attachments(in cell: UIView,comment: NSObject,forMenu: Bool) -> [Self] {
        let c = Model.shared.config
        let wantsSource = forMenu && c[.saveImages] && canSave(comment)
        let wantsBlock = c[.blockMedia] && (forMenu || !c[.blockedImages].isEmpty)
        guard wantsSource || wantsBlock else { return [] }
        let blocked = Model.shared.rules.blockedArt
        // Build 4 stored only pixel hashes. Consult them when present, without
        // rendering remote images for a list containing only stable IDs.
        let legacy = Model.shared.rules.hasLegacyArtwork
        func key(_ stable: @autoclosure () -> String?,_ image: UIImage?) -> String? {
            guard wantsBlock else { return nil }
            guard let stable = stable() else { return pixelKey(image) }
            if legacy, !blocked.contains(stable), let old = pixelKey(image), blocked.contains(old) { return old }
            return stable
        }
        var values: [Self] = []
        if let sticker = obj(comment,"stickerData"), let box = loaded(cell,"ttk_loadedStickerPreview","stickerPreview") {
            let image = preview(box)
            let id = key(string(sticker,"stickerID").flatMap { $0 == "0" || $0.isEmpty ? nil:"s-"+digest("sticker|" + $0) },image)
            let ref = Reference(slot:.sticker,item:sticker)
            values.append(Self(box:box,title:tr("Стикер","Sticker"),icon:"face.smiling",key:id,image:image,
                               source:wantsSource ? ref.file():nil,reference:ref))
        }
        var photos = obj(comment,"imageList") as? [NSObject] ?? []
        let fromAlbum = !photos.isEmpty
        let panel = loaded(cell,"ttk_loadedMultiPhotoPanelView","multiPhotoPanelView")
        let single = singlePhoto(in:cell,comment:comment)
        if photos.isEmpty, let data = single?.data { photos = [data] }
        if photos.isEmpty, let box = single?.box, let image = preview(box) {
            values.append(Self(box:box,title:tr("Фото","Photo"),icon:"photo",
                               key:key(nil,image),image:image,source:nil,reference:Reference(slot:.preview,item:image)))
        }
        for (i,model) in photos.prefix(100).enumerated() {
            let box: UIView?
            if let panel, let thumb = JTCommentThumbnail(panel,i) { box = thumb }
            else if let single, samePhoto(model,single.data) || (single.data == nil && photos.count == 1) { box = single.box }
            else if photos.count == 1 { box = panel }
            else { box = nil }
            guard let box, box.displayed else { continue }
            let original = obj(model,"originUrl")
            let crop = obj(model,"cropUrl")
            let image = preview(box)
            let id = key(mediaKey(original) ?? mediaKey(crop),image)
            let title = photos.count == 1 ? tr("Фото","Photo"):tr("Фото \(i+1)","Photo \(i+1)")
            let reference = Reference(slot:fromAlbum ? .album(i):.detail,item:model)
            values.append(Self(box:box,title:title,icon:"photo",key:id,image:image,
                               source:wantsSource ? reference.file():nil,reference:reference))
        }
        return values
    }
    func remember() {
        guard let key, let image else { return }
        if Visible.blockedPreviews.object(forKey:key as NSString) != nil { return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let thumb = UIGraphicsImageRenderer(size:CGSize(width:50,height:50),format:format).image { _ in
            let factor = min(50/max(image.size.width,1),50/max(image.size.height,1))
            let size = CGSize(width:image.size.width*factor,height:image.size.height*factor)
            image.draw(in:CGRect(x:(50-size.width)/2,y:(50-size.height)/2,width:size.width,height:size.height))
        }
        Visible.blockedPreviews.setObject(thumb,forKey:key as NSString)
    }
    static func unblock(_ key: String) {
        Visible.blockedPreviews.removeObject(forKey:key as NSString)
        Model.shared.config[.blockedImages].removeAll { $0 == key }
    }
    func addOptions(_ options: inout [UIMenuElement],allowSave: Bool,action: Media.Action) {
        let c = Model.shared.config
        var entries = [UIMenuElement]()
        let stale = tr("Изображение изменилось. Откройте меню заново.","The image changed. Reopen the menu.")
        if c[.saveImages], allowSave, source != nil || image != nil {
            func save(_ label: String,_ symbol: String,_ file: MediaSource?,still: Bool = false) {
                let fallback = file == nil ? image:nil
                entries.append(action(label,symbol) { [weak box,reference] comment,cell in
                    let current: Media.Validity = { [weak cell,weak comment,weak box] in
                        guard let cell, let comment, let box, Model.shared.config[.saveImages], Self.canSave(comment),
                              reference.matches(comment,cell:cell,box:box) else { return false }
                        if let file { return reference.file(still:still) == file }
                        return fallback != nil && Self.preview(box) === fallback
                    }
                    guard current() else { Notice.show(stale,in:cell); return }
                    if let file { Transfer.start([file],from:cell,stillCurrent:current) }
                    else if let fallback { Transfer.image(fallback,from:cell,stillCurrent:current) }
                })
            }
            if case .sticker = reference.slot, let source, let still = reference.file(still:true),
               Set(source.mirrors).isDisjoint(with:still.mirrors) {
                save(tr("Сохранить анимацию","Save animation"),"play.square",source)
                save(tr("Сохранить как картинку","Save still image"),"photo",still,still:true)
            } else {
                let label = source != nil ? tr("Сохранить","Save"):tr("Сохранить превью","Save preview")
                save(label,"arrow.down.circle",source)
            }
        }
        if c[.blockMedia], let key {
            let blocked = c[.blockedImages].contains(key)
            let label = blocked ? tr("Убрать из скрытых","Unblock"):tr("Скрывать в комментариях","Block in comments")
            entries.append(action(label,blocked ? "eye":"eye.slash") { comment,cell in
                guard Model.shared.config[.blockMedia] else { return }
                guard let box, reference.matches(comment,cell:cell,box:box) else { Notice.show(stale,in:cell); return }
                if blocked {
                    Self.unblock(key)
                    Notice.show(tr("Изображение снова видно","Image unblocked"),in:cell)
                } else {
                    guard Model.shared.config[.blockedImages].count < 500 else {
                        Notice.show(tr("В списке уже 500 изображений","This list already has 500 images"),in:cell); return
                    }
                    remember()
                    Model.shared.config[.blockedImages].append(key)
                    Notice.show(tr("Изображение скрыто","Image blocked"),in:cell)
                }
            })
        }
        if !entries.isEmpty { options.append(UIMenu(title:title,image:UIImage(systemName:icon),children:entries)) }
    }
}

extension Effect {
    func filterCommentArt(_ cell: UIView,_ model: NSObject) {
        let c = Model.shared.config
        guard c[.blockMedia], !c[.blockedImages].isEmpty else { return }
        let blocked = Model.shared.rules.blockedArt
        for item in DiscussionAttachment.attachments(in:cell,comment:model,forMenu:false) {
            guard let box = item.box, let key = item.key, blocked.contains(key),
                  box.isDescendant(of:cell) else { continue }
            item.remember()
            let id = "JT.image." + String(key.prefix(18))
            if box.subviews.contains(where:{ $0.accessibilityIdentifier == id }) { continue }
            let cover = Control(type:.custom)
            cover.accessibilityIdentifier = id
            cover.frame = box.bounds
            cover.autoresizingMask = [.flexibleWidth,.flexibleHeight]
            cover.backgroundColor = .secondarySystemBackground
            cover.tintColor = .secondaryLabel
            cover.layer.cornerRadius = min(10,box.layer.cornerRadius > 0 ? box.layer.cornerRadius:10)
            let version = revision
            let current: () -> Bool = { [weak self,weak box,weak cell,weak model,reference = item.reference] in
                guard self?.revision == version, let box, let cell, let model,
                      Model.shared.config[.blockMedia], Model.shared.rules.blockedArt.contains(key) else { return false }
                return reference.matches(model,cell:cell,box:box)
            }
            let restore: () -> Bool = { [weak cell] in
                guard let cell, current() else { return false }
                DiscussionAttachment.unblock(key)
                Notice.show(tr("Изображение снова видно","Image unblocked"),in:cell)
                return true
            }
            let allowTitle = tr("Убрать из скрытых","Unblock")
            let showTitle = tr("Показать один раз","Show once")
            let allow = UIAction(title:allowTitle,image:UIImage(systemName:"arrow.uturn.backward")) { _ in _ = restore() }
            let show = UIAction(title:showTitle,image:UIImage(systemName:"eye")) { [weak cover] _ in
                guard current() else { return }
                cover?.isHidden = true
            }
            var style = UIButton.Configuration.plain()
            style.image = UIImage(systemName:"eye.slash")
            style.imagePlacement = .top
            style.imagePadding = 3
            style.contentInsets = .zero
            if box.bounds.width >= 84, box.bounds.height >= 62,
               !box.traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                let caption = NSAttributedString(string:tr("Вернуть…","Restore…"),attributes:[.font:TypeScale.text(12,weight:550)])
                style.attributedTitle = AttributedString(caption)
            }
            cover.configuration = style
            cover.accessibilityLabel = tr("Скрытое изображение","Blocked image")
            cover.accessibilityHint = tr("Показать один раз или убрать из скрытых","Show once or unblock")
            cover.accessibilityCustomActions = [UIAccessibilityCustomAction(name:allowTitle) { _ in restore() }]
            cover.menu = UIMenu(children:[allow,show])
            cover.showsMenuAsPrimaryAction = true
            if !box.isUserInteractionEnabled {
                box.isUserInteractionEnabled = true
                rollback.append { [weak box] in box?.isUserInteractionEnabled = false }
            }
            install(cover,in:box)
        }
    }
}
