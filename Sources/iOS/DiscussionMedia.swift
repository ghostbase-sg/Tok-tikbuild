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
        return Visible.nodes(box,budget:32).compactMap { $0 as? UIImageView }
            .filter { $0.bounds.width >= 28 && $0.bounds.height >= 28 && $0.image != nil && $0.image?.isSymbolImage != true }
            .max(by:{ $0.bounds.width*$0.bounds.height < $1.bounds.width*$1.bounds.height })?.image
    }
    private static func mediaKey(_ item: NSObject?) -> String? {
        for field in ["URI","URLKey"] {
            if let value = string(item,field), !value.isEmpty, value != "0", value.utf8.count <= 1024 {
                return "p-"+digest("photo|" + value)
            }
        }
        return nil
    }
    private static func stickerSource(_ data: NSObject?) -> MediaSource? {
        for kind in ["animatedUrl","staticUrl"] {
            guard let sizes = obj(data,kind) else { continue }
            for field in ["highResolutionURL","midResolutionURL","lowResolutionURL"] {
                if let file = Media.source(obj(sizes,field)) { return file }
            }
        }
        return nil
    }
    static func attachments(in cell: UIView,comment: NSObject,forMenu: Bool) -> [Self] {
        let c = Model.shared.config
        let wantsSource = forMenu && c[.saveImages] && yes(comment,"allowDownloadPhoto")
        let wantsBlock = c[.blockMedia] && (forMenu || !c[.blockedImages].isEmpty)
        guard wantsSource || wantsBlock else { return [] }
        let blocked = wantsBlock ? Set(c[.blockedImages]):[]
        // Build 4 stored only pixel hashes. Consult them when present, without
        // rendering remote images for a list containing only stable IDs.
        let legacy = blocked.contains { $0.count == 64 }
        func key(_ stable: @autoclosure () -> String?,_ image: UIImage?) -> String? {
            guard wantsBlock else { return nil }
            guard let stable = stable() else { return pixelKey(image) }
            if legacy, !blocked.contains(stable), let old = pixelKey(image), blocked.contains(old) { return old }
            return stable
        }
        var values: [Self] = []
        if let sticker = obj(comment,"stickerData"), let box = obj(cell,"stickerPreview") as? UIView, box.displayed {
            let image = preview(box)
            let id = key(string(sticker,"stickerID").flatMap { $0 == "0" || $0.isEmpty ? nil:"s-"+digest("sticker|" + $0) },image)
            values.append(Self(box:box,title:tr("Стикер","Sticker"),icon:"face.smiling",key:id,image:image,
                               source:wantsSource ? stickerSource(sticker):nil))
        }
        let photos = obj(comment,"imageList") as? [NSObject] ?? []
        let panel = obj(cell,"multiPhotoPanelView") as? UIView
        let single = obj(cell,"photoPreview") as? UIView
        if photos.isEmpty, let box = single, box.displayed, let image = preview(box) {
            values.append(Self(box:box,title:tr("Фото","Photo"),icon:"photo",
                               key:key(nil,image),image:image,source:nil))
        }
        for (i,model) in photos.prefix(100).enumerated() {
            let box: UIView?
            if let panel, panel.displayed, let thumb = JTCommentThumbnail(panel,i) { box = thumb }
            else if i == 0, let single, single.displayed { box = single }
            else { box = nil }
            guard let box, box.displayed else { continue }
            let original = obj(model,"originUrl")
            let crop = obj(model,"cropUrl")
            let image = preview(box)
            let id = key(mediaKey(original) ?? mediaKey(crop),image)
            let title = photos.count == 1 ? tr("Фото","Photo"):tr("Фото \(i+1)","Photo \(i+1)")
            let source = wantsSource ? Media.source(original) ?? Media.source(crop):nil
            values.append(Self(box:box,title:title,icon:"photo",key:id,image:image,source:source))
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
        if c[.saveImages], allowSave, source != nil || image != nil {
            let label = source != nil ? tr("Сохранить","Save"):tr("Сохранить превью","Save preview")
            entries.append(action(label,"arrow.down.circle") { comment,cell in
                guard yes(comment,"allowDownloadPhoto"), Model.shared.config[.saveImages] else { return }
                if let source { Transfer.start([source],from:cell) }
                else if let image { Transfer.image(image,from:cell) }
            })
        }
        if c[.blockMedia], let key {
            let blocked = c[.blockedImages].contains(key)
            let label = blocked ? tr("Убрать из скрытых","Unblock"):tr("Скрывать в комментариях","Block in comments")
            entries.append(action(label,blocked ? "eye":"eye.slash") { _,cell in
                guard Model.shared.config[.blockMedia] else { return }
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
        let blocked = Set(c[.blockedImages])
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
            cover.setImage(UIImage(systemName:"eye.slash"),for:.normal)
            cover.accessibilityLabel = tr("Скрытое изображение","Blocked image")
            let show = UIAction(title:tr("Показать один раз","Show once"),image:UIImage(systemName:"eye")) { [weak cover,weak cell,weak model] _ in
                guard let cell, let model, obj(cell,"commentModel") === model else { return }
                cover?.isHidden = true
            }
            let allow = UIAction(title:tr("Убрать из скрытых","Unblock"),image:UIImage(systemName:"eye.circle")) { [weak cell,weak model] _ in
                guard let cell, let model, obj(cell,"commentModel") === model else { return }
                DiscussionAttachment.unblock(key)
            }
            cover.menu = UIMenu(children:[show,allow])
            cover.showsMenuAsPrimaryAction = true
            if !box.isUserInteractionEnabled {
                box.isUserInteractionEnabled = true
                rollback.append { [weak box] in box?.isUserInteractionEnabled = false }
            }
            install(cover,in:box)
        }
    }
}
