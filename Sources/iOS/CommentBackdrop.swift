import UIKit

/// Only adjust the known sheet, list and row backgrounds. A view's alpha is
/// inherited by all its descendants, including photos, controls and stickers.
extension Effect {
    func discussionBackground(_ root:UIView,table:UITableView?,opacity:CGFloat,controller:NSObject? = nil) {
        guard opacity >= 0, opacity < 1 else { return }
        // A reused panel can still point at its previous list. Its header,
        // footer and background must move together with the verified table.
        let table = table.flatMap { $0.isDescendant(of:root) ? $0:nil }
        var planes = [UIView]()
        var known = Set<ObjectIdentifier>()
        func add(_ v:UIView?) {
            guard let v, !(v is UIControl || v is UILabel || v is UIImageView || v is UITextView || v is JTDecoration),
                  known.insert(ObjectIdentifier(v)).inserted else { return }
            planes.append(v)
        }
        // Some panel revisions put the list inside the arch, others make the
        // header and list siblings. Walk only each known path up to this sheet.
        func path(_ v:UIView?) {
            guard let v, v !== root, v.isDescendant(of:root) else { return }
            var ancestors = [v]
            var next = v.superview
            while let p = next, p !== root { ancestors.append(p); next = p.superview }
            for p in ancestors.reversed() { add(p) }
        }
        add(root)
        path(table)
        if let background = table?.backgroundView { add(background) }
        let baseCount = planes.count
        if let controller {
            for key in ["archView","listHeaderView","bottomBarView"] {
                guard let part = obj(controller,key) as? UIView, part.isDescendant(of:root) else { continue }
                path(part)
                if matches(part,"TTKCommentArchContainerView") { path(obj(part,"headerView") as? UIView) }
                if matches(part,"AWECommentListHeaderView") { path(obj(part,"contentView") as? UIView) }
            }
        }
        add(table?.tableHeaderView)
        add(table?.tableFooterView)
        // Layering two copies of a 40% tint gives 64%. Paint the main sheet
        // once, then make structural descendants clear. A disjoint header or
        // footer only gets its own tint if no ancestor already paints it.
        var painted = [UIView]()
        for (index,plane) in planes.enumerated() {
            if let header = plane as? UITableViewHeaderFooterView {
                commentSection(header)
                continue
            }
            let covered = painted.contains { plane.isDescendant(of:$0) } ||
                (index < baseCount && !painted.isEmpty)
            if setCommentPaint(on:plane,opacity:covered ? 0:opacity), !covered { painted.append(plane) }
        }
    }

    /// The table supplies the only fill under each row. This also covers
    /// UIKit's optional background configurations on newer host revisions.
    func commentRow(_ row:UIView) {
        guard let cell = row as? UITableViewCell else {
            setCommentPaint(on:row,opacity:0)
            return
        }
        clearConfiguration(cell,\.backgroundConfiguration)
        setCommentPaint(on:cell,opacity:0)
        setCommentPaint(on:cell.contentView,opacity:0)
        if let backing = cell.backgroundView { setCommentPaint(on:backing,opacity:0) }
    }

    func commentSection(_ view:UIView) {
        if let section = view as? UITableViewHeaderFooterView {
            clearConfiguration(section,\.backgroundConfiguration)
            setCommentPaint(on:section.contentView,opacity:0)
            if let bg = section.backgroundView { setCommentPaint(on:bg,opacity:0) }
        } else {
            setCommentPaint(on:view,opacity:0)
        }
        if matches(view,"AWESubCommentFooterView"), let content = obj(view,"customContainerView") as? UIView,
           content.isDescendant(of:view) { setCommentPaint(on:content,opacity:0) }
        if matches(view,"AWECommentListHeaderView"), let content = obj(view,"contentView") as? UIView,
           content.isDescendant(of:view) { setCommentPaint(on:content,opacity:0) }
    }

    private func clearConfiguration<T:UIView>(_ target:T,_ key:ReferenceWritableKeyPath<T,UIBackgroundConfiguration?>) {
        guard let before = target[keyPath:key] else { return }
        var after = before
        after.backgroundColorTransformer = nil
        after.backgroundColor = .clear
        after.visualEffect = nil
        guard before != after else { return }
        target[keyPath:key] = after
        rollback.append { [weak target] in
            // UIKit may relayout this section while the sheet is open. Keep
            // any new insets, corners and strokes, and respect a replaced fill.
            guard let target, var current = target[keyPath:key], current.backgroundColor == .clear,
                  current.backgroundColorTransformer == nil, current.visualEffect == nil else { return }
            current.backgroundColor = before.backgroundColor
            current.backgroundColorTransformer = before.backgroundColorTransformer
            current.visualEffect = before.visualEffect
            target[keyPath:key] = current
        }
    }

    @discardableResult
    private func setCommentPaint(on plane:UIView,opacity:CGFloat) -> Bool {
        guard !(plane is UIControl || plane is UILabel || plane is UIImageView || plane is UITextView || plane is JTDecoration) else { return false }
        let before = plane.backgroundColor
        let paint = before.map { $0.resolvedColor(with:plane.traitCollection).cgColor.alpha > 0 } ?? false
        let blur = plane as? UIVisualEffectView
        let oldEffect = blur?.effect
        guard paint || oldEffect != nil else { return false }
        let original = paint ? (before ?? .systemBackground):.systemBackground
        let after:UIColor = opacity == 0 ? .clear:UIColor { traits in
            let color = original.resolvedColor(with:traits)
            return color.withAlphaComponent(color.cgColor.alpha * opacity)
        }
        let opaque = plane.isOpaque
        if oldEffect != nil { blur?.effect = nil }
        plane.isOpaque = false
        plane.backgroundColor = after
        rollback.append { [weak plane] in
            guard let plane else { return }
            // Reuse, a theme change or an expansion can give this same view a
            // different background. Restore only what this effect still owns.
            if plane.backgroundColor == after {
                plane.backgroundColor = before
                if opaque && !plane.isOpaque { plane.isOpaque = true }
            }
            if let oldEffect, let blur = plane as? UIVisualEffectView, blur.effect == nil { blur.effect = oldEffect }
        }
        return true
    }
}
