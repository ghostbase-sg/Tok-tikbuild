import UIKit
import AVKit

@MainActor
private enum Scroll {
    static var skipped = 0
    static var last = Date.distantPast
    static func next(_ root: UIView) -> Bool {
        guard let cell = Visible.cell(root), let list = cell.ancestor(UIScrollView.self),
              !list.isTracking, !list.isDragging, !list.isDecelerating,
              list.bounds.height > 300, cell.bounds.height > 0.7*list.bounds.height,
              abs(cell.convert(cell.bounds,to:list).midY-list.bounds.midY) < list.bounds.height*0.26 else { return false }
        if Date().timeIntervalSince(last) > 2 { skipped = 0 }
        guard skipped < 12 else { return false }
        if let cv = list as? UICollectionView, let row = cell as? UICollectionViewCell,
           let path = cv.indexPath(for:row), path.item+1 < cv.numberOfItems(inSection:path.section) {
            cv.scrollToItem(at:IndexPath(item:path.item+1,section:path.section),at:.centeredVertically,animated:false)
        } else if let table = list as? UITableView, let row = cell as? UITableViewCell,
                  let path = table.indexPath(for:row), path.row+1 < table.numberOfRows(inSection:path.section) {
            table.scrollToRow(at:IndexPath(row:path.row+1,section:path.section),at:.middle,animated:false)
        } else { return false }
        skipped += 1
        last = Date()
        return true
    }
}

extension Effect {
    static let buttonFields = ["likes":"i18nTitleButton","comments":"commentButton","shares":"shareButton","saves":"favoriteButton"]
    func rightButton(_ button: UIView) {
        let c = Model.shared.config
        guard let flag = Flag(rawValue:role), let count = Recognition.counter(for:flag) else { return }
        let label = obj(button,"label") as? UIView
        if c[flag], c[count] { hide(button); return }
        if c[count], let label { hide(label) }
        if c[flag] {
            let icons = ["buttonImageView","aweImageView"].compactMap { obj(button,$0) as? UIView }
            for icon in icons where icon !== button && icon !== label { hide(icon) }
            if !icons.isEmpty && button.isUserInteractionEnabled {
                button.isUserInteractionEnabled = false
                rollback.append { [weak button] in button?.isUserInteractionEnabled = true }
            }
        }
    }
    func feed(_ owner: NSObject,_ view: UIView) {
        guard let post = obj(owner,"model"), matches(post,"AWEAwemeModel"), let id = string(post,"itemID") else { return }
        identity = id
        let config = Model.shared.config
        let nodes = Visible.nodes(view,budget:550)
        if config.filtersFeed {
            var entry = Recognition.feed(nodes.filter { $0 is UIButton || $0.isAccessibilityElement || $0 is UILabel }
                .map { String(Visible.title($0).prefix(120)) })
            entry.labels = [string(post,"descriptionString") ?? ""]
            entry.author = string(obj(post,"author"),"uniqueIDForShow") ?? entry.author
            if yes(post,"isAds") { entry.kinds.insert(.ads) }
            if yes(post,"isLive") { entry.kinds.insert(.live) }
            if yes(post,"isRepost") { entry.kinds.insert(.reposts) }
            if entry.reposter == nil, let uid = string(post,"repostFeedRecallUserID"), uid != "0",
               config[.exceptions].allSatisfy({account($0).allSatisfy(\.isNumber)}) { entry.reposter = uid }
            if obj(post,"productData") != nil { entry.kinds.insert(.shop) }
            if yes(obj(post,"aigcInfoModel"),"isAIGC") || (number(obj(post,"aigcInfoModel"),"aigcLabelType")?.intValue ?? 0) > 0 {
                entry.kinds.insert(.ai)
            }
            if yes(post,"isUserRecommendBigCard") || yes(post,"isRecommendUserCard") || yes(post,"isRecommendFriend") {
                entry.kinds.insert(.accounts)
            }
            if let reason = Model.shared.rules.reason(entry) {
                let name = Flag(rawValue:reason)?.title ?? Group(rawValue:reason)?.title ?? ""
                if Scroll.next(view) { return }
                let reveal = Control(type:.custom)
                reveal.frame = view.bounds
                reveal.autoresizingMask = [.flexibleWidth,.flexibleHeight]
                reveal.backgroundColor = .black
                reveal.titleLabel?.numberOfLines = 2
                reveal.titleLabel?.textAlignment = .center
                reveal.setTitle(name + "\n" + tr("Показать публикацию","Show post"),for:.normal)
                reveal.addAction(UIAction { [weak reveal] _ in reveal?.removeFromSuperview() },for:.touchUpInside)
                install(reveal,in:view)
                later(0.35) { [weak view,weak reveal] _,controller in
                    guard let view, reveal?.superview === view, obj(controller,"model") === post else { return }
                    if Scroll.next(view) { reveal?.removeFromSuperview() }
                }
                return
            }
        }
        applyOverlays(nodes,view)
        if config.customHeader { header(view) }
        if config[.date] || config[.region] {
            var parts: [String] = []
            if config[.date], let value = number(post,"createTime")?.doubleValue, value > 0 {
                let date = Date(timeIntervalSince1970:value >= 1e12 ? value/1000:value)
                parts.append(date.formatted(date:.numeric,time:.standard))
            }
            if config[.region], let region = string(post,"region"), region.count == 2 {
                let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
                if let title = locale.localizedString(forRegionCode:region.uppercased()) { parts.append(title) }
            }
            if !parts.isEmpty {
                let label = stamp(parts.joined(separator:" · "),in:view)
                label.frame.origin = CGPoint(x:14,y:view.safeAreaInsets.top+56)
            }
        }
        let menu = Media.actions(post,view)
        if !menu.isEmpty { actionMenu(menu,in:view) }
        if config[.progress] || config[.pip] || config[.background] || config.speed != 1 {
            later(0.28) { [weak view] effect,item in
                guard let view, view.displayed, obj(item,"model") === post else { return }
                effect.attachPlayer(view,post:post)
            }
        }
    }
    func stamp(_ text: String,in root: UIView) -> Badge {
        let label = Badge()
        label.text = "  " + text + "  "
        label.font = .monospacedDigitSystemFont(ofSize:11,weight:.semibold)
        label.backgroundColor = UIColor.black.withAlphaComponent(0.54)
        label.textColor = .white
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.layer.cornerRadius = 6
        label.clipsToBounds = true
        label.sizeToFit()
        label.frame.size = CGSize(width:min(label.bounds.width,max(0,root.bounds.width-12)),height:21)
        install(label,in:root)
        return label
    }
    func actionMenu(_ menu: [UIMenuElement],in view: UIView) {
        let button = Control(type:.custom)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        button.layer.cornerRadius = 18
        button.setImage(UIImage(systemName:"ellipsis"),for:.normal)
        button.accessibilityLabel = tr("Действия JerkTok","JerkTok actions")
        button.menu = UIMenu(children:menu)
        button.showsMenuAsPrimaryAction = true
        button.autoresizingMask = .flexibleLeftMargin
        button.frame = CGRect(x:max(0,view.bounds.width-48),y:view.safeAreaInsets.top+55,width:36,height:36)
        install(button,in:view)
    }
    private func overlayRole(_ view: UIView) -> Flag? {
        switch NSStringFromClass(type(of:view)) {
        case "AWEPlayInteractionAuthorUserNameButton": return .author
        case "AWEPlayInteractionDescriptionLabel","AWEPlayInteractionDescriptionTailLabel": return .description
        case "AWEPlayInteractionMusicView": return .music
        default: return Recognition.overlay(Visible.title(view))
        }
    }
    private func applyOverlays(_ views:[UIView],_ cell: UIView) {
        let config = Model.shared.config
        if config[.noRefresh], let list = cell.ancestor(UIScrollView.self),
           let refresh = list.refreshControl, !refresh.isRefreshing, refresh.isEnabled {
            refresh.isEnabled = false
            rollback.append { [weak refresh] in refresh?.isEnabled = true }
        }
        for view in views {
            if config[.noDouble], view.bounds.width >= cell.bounds.width * 0.75 {
                for case let tap as UITapGestureRecognizer in view.gestureRecognizers ?? []
                    where tap.numberOfTapsRequired == 2 && tap.numberOfTouchesRequired == 1 && tap.isEnabled {
                    tap.isEnabled = false
                    rollback.append { [weak tap] in tap?.isEnabled = true }
                }
            }
            guard view !== cell, view.bounds.height < cell.bounds.height * 0.5,
                  let role = overlayRole(view) else { continue }
            if matches(view,"AWEFeedVideoButton") { continue }
            if let count = Recognition.counter(for:role) {
                let close = view.subviews + (view.superview?.subviews ?? []).filter {
                    abs($0.center.x-view.center.x) < 22 && abs($0.frame.minY-view.frame.maxY) < 22
                }
                if config[count] {
                    for case let label as UILabel in close where Recognition.numeric(label.text ?? "") { hide(label) }
                }
                if config[role] {
                    if !config[count], view.subviews.contains(where:{ $0 is UILabel && Recognition.numeric(Visible.title($0)) }),
                       let icon = (view as? UIButton)?.imageView ?? view.subviews.compactMap({$0 as? UIImageView}).first {
                        hide(icon)
                    } else { hide(view) }
                }
            } else if config[role] { hide(view) }
        }
    }
    func cover(_ cell: UIView) {
        guard let stat = obj(obj(cell,"model"),"statistics") else { return }
        func count(_ key:String) -> String? {
            guard let value = number(stat,key)?.int64Value, value >= 0 else { return nil }
            return value.formatted(.number.notation(.compactName))
        }
        var fields: [String] = []
        if let n = count("diggCount") { fields.append("♥ \(n)") }
        if let n = count("commentCount") { fields.append("◌ \(n)") }
        if let n = count("shareCount") { fields.append("↗ \(n)") }
        if !fields.isEmpty {
            let label = stamp(fields.joined(separator:"  "),in:cell)
            label.frame.origin = CGPoint(x:6,y:6)
        }
    }
}
