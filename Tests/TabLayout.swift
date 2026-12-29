import UIKit

// Use actual UIKit controls and hit testing. The app supplies the private
// bar subclasses on device; the simulator only supplies their view graph.
@MainActor
enum TabLayoutChecks {
    private final class Button:UIControl {
        @objc let titleLabel = UILabel()
        @objc var contentView:UIView?
        @objc var title:String { titleLabel.text ?? "" }
        var relocated:(() -> Void)?
        override var center:CGPoint {
            didSet { if oldValue != center { relocated?() } }
        }
        init(_ text:String,_ rect:CGRect) {
            super.init(frame:rect)
            titleLabel.text = text
            titleLabel.font = .systemFont(ofSize:16,weight:.semibold)
            titleLabel.textAlignment = .center
            titleLabel.frame = bounds
            titleLabel.autoresizingMask = [.flexibleWidth,.flexibleHeight]
            accessibilityLabel = text
            addSubview(titleLabel)
        }
        required init?(coder:NSCoder) { nil }
    }

    private final class Contents:UIView {
        @objc let textLabel = UILabel()
        @objc let imageView = UIImageView()
        var inset:CGFloat = 0
        override func layoutSubviews() {
            super.layoutSubviews()
            imageView.bounds.size = CGSize(width:24,height:24)
            imageView.center = CGPoint(x:bounds.midX+inset,y:bounds.midY-6)
            textLabel.frame = CGRect(x:0,y:bounds.height-15,width:bounds.width,height:14)
        }
    }

    private final class Strip:UIView {
        @objc var itemList = [UIView]()
        @objc let scrollView = UIScrollView()
        @objc let indicatorView = UIView()
        @objc var selectedIndex = 2
    }

    private final class Bar:UIView {
        @objc var buttons = [UIView]()
        @objc var isLiquidGlassTabBarChromeEnabled = false
    }

    private static func checkHit(_ target:UIView,in host:UIView,atX x:CGFloat? = nil) {
        let frame = target.convert(target.bounds,to:host)
        let point = CGPoint(x:x ?? frame.midX,y:frame.midY)
        let hit = host.hitTest(point,with:nil)
        precondition(hit === target || hit?.isDescendant(of:target) == true,"Tab hit area is out of sync")
    }

    static func run(_ window:UIWindow) {
        let config = Model.shared.config
        let names = TabLayout.names
        let top = TabLayout.topNames
        let root = UIView(frame:window.bounds)
        window.addSubview(root)
        defer {
            FeedTabLayout.reset()
            TabLayout.topNames = top
            TabLayout.names = names
            Model.shared.config = config
            root.removeFromSuperview()
        }
        let header = Strip(frame:CGRect(x:0,y:window.safeAreaInsets.top,width:root.bounds.width,height:52))
        root.addSubview(header)
        let scroll = header.scrollView
        scroll.frame = header.bounds.insetBy(dx:43,dy:0)
        scroll.contentSize = CGSize(width:420,height:52)
        header.addSubview(scroll)
        var left = CGFloat(0)
        for (text,width) in [("Друзья",CGFloat(76)),("Подписки",104),("Рекомендации",142)] {
            let button = Button(text,CGRect(x:left,y:0,width:width,height:48))
            left += width
            scroll.addSubview(button)
            header.itemList.append(button)
        }
        let marker = header.indicatorView
        marker.frame = CGRect(x:header.itemList[2].center.x-12,y:49,width:24,height:2)
        marker.isUserInteractionEnabled = false
        scroll.addSubview(marker)
        let originals = header.itemList.map(\.frame)
        let indicatorFrame = marker.frame
        let feed = header.itemList[2]
        var c = Settings()
        c[.topTabs] = ["friends","following"]
        Model.shared.config = c
        func checkCentered() {
            let title = feed.convert(feed.bounds,to:root)
            precondition(abs(title.midX-root.bounds.midX) < 0.5 && title.width == originals[2].width)
            precondition(abs(marker.convert(marker.bounds,to:root).midX-title.midX) < 0.5 && !marker.isHidden)
            precondition(header.itemList[0].isHidden && header.itemList[1].isHidden)
            checkHit(feed,in:root,atX:root.bounds.midX)
        }
        FeedTabLayout.update(header)
        checkCentered()
        // Native paging can rewrite both the cells and the scroll offset.
        scroll.contentOffset.x = 23
        feed.frame = originals[2]
        marker.frame = indicatorFrame
        FeedTabLayout.update(header)
        checkCentered()
        c[.topTabs] = ["friends"]
        Model.shared.config = c
        FeedTabLayout.refresh()
        let following = header.itemList[1]
        let pair = following.convert(following.bounds,to:root).union(feed.convert(feed.bounds,to:root))
        precondition(!following.isHidden && abs(pair.midX-root.bounds.midX) < 0.5)
        checkHit(following,in:root)
        checkHit(feed,in:root)
        FeedTabLayout.reset()
        precondition(header.itemList.map(\.frame) == originals && marker.frame == indicatorFrame)
        precondition(!header.itemList.contains(where:\.isHidden) && scroll.isScrollEnabled)
        // A narrow native strip can itself be aligned against Search.
        // The entire hit target must move without clipping the Russian text.
        scroll.frame = CGRect(x:root.bounds.maxX-194,y:0,width:148,height:52)
        let narrow = scroll.frame
        scroll.contentOffset.x = 175
        c[.topTabs] = ["friends","following"]
        Model.shared.config = c
        FeedTabLayout.update(header)
        checkCentered()
        let title = feed.convert(feed.bounds,to:scroll)
        precondition(scroll.bounds.contains(title))
        FeedTabLayout.reset()
        precondition(scroll.frame == narrow)
        header.removeFromSuperview()

        let bar = Bar(frame:CGRect(x:0,y:root.bounds.height-92,width:root.bounds.width,height:88))
        root.addSubview(bar)
        let space = (bar.bounds.width-36)/5
        for (i,title) in ["Главная","Друзья","+","Входящие","Профиль"].enumerated() {
            let button = Button(title,CGRect(x:18+CGFloat(i)*space,y:0,width:space,height:58))
            button.isSelected = i == 0
            button.isAccessibilityElement = true
            if title != "+" {
                let content = Contents(frame:button.bounds)
                content.inset = i == 0 ? 2:i == 4 ? -2:0
                content.autoresizingMask = [.flexibleWidth,.flexibleHeight]
                content.isUserInteractionEnabled = false
                content.textLabel.text = title
                content.addSubview(content.textLabel)
                content.addSubview(content.imageView)
                button.titleLabel.removeFromSuperview()
                button.contentView = content
                button.addSubview(content)
                content.setNeedsLayout()
                content.layoutIfNeeded()
                button.layoutIfNeeded()
            }
            bar.addSubview(button)
            bar.buttons.append(button)
        }
        let frames = bar.buttons.map(\.frame)
        let effect = Effect()
        func checkSpacing(_ order:[Int]) {
            let buttons = order.map { bar.buttons[$0] }
            let centers = buttons.map { $0.center.x }
            let step = centers[1]-centers[0]
            precondition(step >= 44 && abs((centers[0]+centers.last!)/2-bar.bounds.midX) < 0.5)
            for i in buttons.indices {
                let button = buttons[i]
                precondition(abs(centers[i]-(centers[0]+CGFloat(i)*step)) < 0.5)
                precondition(!button.isHidden && abs(button.bounds.width-step) < 0.5)
                if let content = (button as? Button)?.contentView as? Contents {
                    let glyph = content.imageView.convert(content.imageView.bounds,to:bar)
                    precondition(abs(glyph.midX-centers[i]) < 0.5 && content.textLabel.isHidden)
                    precondition(abs(glyph.midY-button.center.y) < 0.5)
                }
                checkHit(button,in:bar)
                checkHit(button,in:bar,atX:button.frame.minX+2)
                checkHit(button,in:bar,atX:button.frame.maxX-2)
            }
        }
        c[.dock] = true
        c[.glass] = true
        c[.tabIndicator] = true
        c[.noTitles] = true
        c[.centered] = true
        c[.hiddenTabs] = ["friends"]
        Model.shared.config = c
        effect.layoutTabs(bar)
        checkSpacing([0,2,3,4])
        let active = bar.subviews.filter { $0 is JTDecoration }
        precondition(active.count == 1 && active[0].bounds.height > 32 && !active[0].isHidden)
        precondition(abs(active[0].center.x-bar.buttons[0].center.x) < 0.5)
        for i in bar.buttons.indices { bar.buttons[i].frame = frames[i] }
        bar.buttons[1].isHidden = false
        (bar.buttons[0] as? UIControl)?.isSelected = false
        (bar.buttons[3] as? UIControl)?.isSelected = true
        effect.reflow?()
        checkSpacing([0,2,3,4])
        precondition(bar.buttons[1].isHidden && abs(active[0].center.x-bar.buttons[3].center.x) < 0.5)
        effect.undo()
        for i in bar.buttons.indices {
            precondition(!bar.buttons[i].isHidden && abs(frames[i].midX-bar.buttons[i].frame.midX) < 0.1)
            if let content = (bar.buttons[i] as? Button)?.contentView as? Contents {
                precondition(!content.textLabel.isHidden && content.imageView.transform.isIdentity)
            }
        }
        bar.isLiquidGlassTabBarChromeEnabled = true
        c[.tabOrder] = ["profile","home","+","inbox"]
        Model.shared.config = c
        let home = bar.buttons[0] as! Button
        var callbacks = 0
        let priorBar = Host.instance.tabs
        home.relocated = { [weak bar] in
            guard let bar else { return }
            precondition(TabLayout.isUpdating(bar))
            callbacks += 1
            Host.instance.receive(bar,"tabs")
        }
        effect.layoutTabs(bar)
        checkSpacing([4,0,2,3])
        precondition(!bar.subviews.contains { $0 is JTDecoration },"Native glass must not have a second indicator")
        let initialCallbacks = callbacks
        effect.reflow?()
        precondition(initialCallbacks > 0 && callbacks == initialCallbacks && !TabLayout.isUpdating(bar))
        effect.undo()
        precondition(callbacks > initialCallbacks && !TabLayout.isUpdating(bar) && Host.instance.tabs === priorBar)
        home.relocated = nil
        c[.hiddenTabs] = ["friends","profile"]
        Model.shared.config = c
        effect.layoutTabs(bar)
        checkSpacing([0,2,3])
        let recovery = bar.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }
        precondition(recovery?.count == 1 && recovery?.first?.numberOfTouchesRequired == 2)
        precondition(bar.buttons[0].accessibilityCustomActions?.count == 1)
        Model.shared.config[.dock] = false
        effect.undo()
        precondition(bar.gestureRecognizers?.isEmpty != false && bar.buttons[0].accessibilityCustomActions?.isEmpty != false)
        precondition(!bar.buttons.contains(where:\.isHidden) && !TabLayout.isUpdating(bar))
    }
}
