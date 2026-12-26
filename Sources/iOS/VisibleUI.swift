import UIKit
import AVFoundation
import CryptoKit

@MainActor
enum Visible {
    static weak var source: UIView?
    // Keep only small local thumbnails while this process is running. Nothing in settings exports.
    static let blockedPreviews: NSCache<NSString,UIImage> = {
        let c = NSCache<NSString,UIImage>()
        c.countLimit = 200
        return c
    }()
    // Work on materialized, visible native views only. Never read text input, web content or messages.
    static func nodes(_ root: UIView, budget: Int = 1400) -> [UIView] {
        var queue = [root], result: [UIView] = []
        let clip = root.bounds.insetBy(dx:-1,dy:-1)
        var remaining = budget
        while let v = queue.popLast(), remaining > 0 {
            remaining -= 1
            if v !== root {
                guard !v.isHidden, v.alpha > 0.01, !v.bounds.isEmpty, !(v is UITextField), !(v is UITextView),
                      !(v is UISearchBar), !(v is JTDecoration), !v.isFirstResponder,
                      clip.intersects(v.convert(v.bounds,to:root)) else { continue }
            }
            result.append(v)
            if v is UILabel || v is UIImageView || v is UISwitch { continue }
            queue.append(contentsOf:v.subviews.prefix(100).reversed())
        }
        return result
    }
    static func title(_ v: UIView) -> String {
        if let button = v as? UIButton, let t = button.currentTitle, !t.isEmpty { return t }
        if let label = v as? UILabel { return label.text ?? "" }
        return v.accessibilityLabel ?? ""
    }
    static func key(_ v: UIView) -> String {
        normal(String(title(v).prefix(250)))
    }
    static func cell(_ v: UIView) -> UIView? {
        var p: UIView? = v
        while let x = p {
            if x is UITableViewCell || x is UICollectionViewCell { return x }
            p = x.superview
        }
        return nil
    }
    static func privacy(_ flag: Flag) -> UISwitch? {
        guard Host.supported, let root = source else { return nil }
        let rows = nodes(root)
        let labels: [Flag:Set<String>] = [
            .profiles:["история просмотров профиля","profile view history","profile views"],
            .posts:["история просмотров публикаций","post view history","post views"],
            .active:["статус активности","activity status","сетевой статус"],
            .read:["статус прочтения","read status","read receipts","отчеты о прочтении","отчёты о прочтении"]
        ]
        guard let names = labels[flag] else { return nil }
        let results = rows.compactMap { $0 as? UISwitch }.filter { toggle in
            guard toggle.isEnabled, toggle.allControlEvents.contains(.valueChanged) else { return false }
            if names.contains(key(toggle)) { return true }
            guard let box = cell(toggle) else { return false }
            let content = nodes(box,budget:40)
            return content.filter { $0 is UISwitch }.count == 1 &&
                content.contains { $0 is UILabel && names.contains(key($0)) }
        }
        return results.count == 1 ? results.first : nil
    }
    static func commentsRoot(_ elements: [UIView]) -> UIScrollView? {
        let marker = elements.contains { v in
            guard v is UILabel || v is UIButton else { return false }
            let s = key(v)
            return s == "comments" || s == "комментарии" || s.hasPrefix("комментарии (") ||
                s.hasSuffix(" comments") || s.hasSuffix(" комментариев") || s.hasPrefix("comments (")
        }
        guard marker else { return nil }
        for case let list as UIScrollView in elements where list is UITableView || list is UICollectionView {
            let frame = list.bounds
            guard frame.height > 125, frame.width > 240, !list.isPagingEnabled else { continue }
            if nodes(list,budget:450).contains(where:{ ["reply","ответить"].contains(key($0)) }) { return list }
        }
        return nil
    }
    static func commentRows(_ list: UIScrollView) -> [UIView] {
        if let t = list as? UITableView { return t.visibleCells }
        if let c = list as? UICollectionView { return c.visibleCells }
        return []
    }
    static func text(_ row: [UIView]) -> String? {
        let labels = row.compactMap { $0 as? UILabel }.filter {
            let value = key($0)
            return !value.isEmpty && !["reply","ответить","author","автор","like","нравится"].contains(value)
                && !value.hasPrefix("view ") && !value.hasPrefix("показать ") && !(value.allSatisfy(\.isNumber))
        }
        guard let body = labels.first(where:{ $0.numberOfLines != 1 }) ?? labels.dropFirst().first else { return nil }
        return body.text
    }
    static func sticker(_ row: [UIView]) -> UIImage? {
        row.compactMap { $0 as? UIImageView }.first {
            $0.bounds.width >= 64 && $0.bounds.height >= 56 && $0.bounds.width <= 320 && $0.bounds.height <= 330
        }?.image
    }
    static func imageID(_ image: UIImage,remember:Bool = false) -> String? {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let image = UIGraphicsImageRenderer(size:CGSize(width:32,height:32),format:f).image { _ in
            image.draw(in:CGRect(x:0,y:0,width:32,height:32))
        }
        guard let pixels = image.pngData() else { return nil }
        let id = SHA256.hash(data:pixels).map { String(format:"%02x",$0) }.joined()
        if remember { blockedPreviews.setObject(image,forKey:id as NSString) }
        return id
    }
    static func player(_ nodes: [UIView]) -> (UIView,AVPlayer)? {
        for v in nodes where v.bounds.width > 180 && v.bounds.height > 170 {
            let layers = [v.layer]+(v.layer.sublayers ?? [])
            for case let l as AVPlayerLayer in layers where !l.isHidden && l.opacity > 0 {
                guard let p = l.player, let item = p.currentItem, item.status == .readyToPlay,
                      let url = (item.asset as? AVURLAsset)?.url, ["file","https"].contains(url.scheme ?? ""),
                      !item.asset.hasProtectedContent else { continue }
                return (v,p)
            }
        }
        return nil
    }
}

protocol JTDecoration: AnyObject {}
