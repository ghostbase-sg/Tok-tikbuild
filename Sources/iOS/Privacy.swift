import UIKit
import SwiftUI

@MainActor
final class Privacy: ObservableObject {
    enum Status { case pending, off, busy, on, unavailable, combined }
    static let shared = Privacy()
    @Published private(set) var marks: [Flag:Status] = [:]
    private var lastAttempt: [PrivacyControl:TimeInterval] = [:]
    private var previous: [Flag] = []
    private var generation = 0

    func sync(_ config: Settings) {
        let selection = config.wantsPrivacy
        guard selection != previous else { return }
        previous = selection
        generation &+= 1
        if !marks.isEmpty { marks = [:] }
        lastAttempt = [:]
    }
    private func record(_ key: PrivacyControl,_ value: Status) {
        var next = marks
        for flag in key.required where previous.contains(flag) { next[flag] = value }
        if next != marks { marks = next }
    }
    @MainActor private struct Row {
        let model: NSObject
        let control: UIView
        let key: PrivacyControl
        let stateKey: String
        var loading: Bool {
            ["isLoading","isCellLoading"].contains { yes(model,$0) } ||
                ["loading","isAnimating","isDeferring","isUserInteracting"].contains { yes(control,$0) }
        }
        var state: Bool? {
            guard let actual = (number(control,"on") ?? number(control,"isOn"))?.boolValue,
                  number(model,stateKey)?.boolValue == actual else { return nil }
            return actual
        }
        var available: Bool {
            guard control.isUserInteractionEnabled, control.displayed, let window = control.window, window.isKeyWindow,
                  let target = window.hitTest(control.convert(CGPoint(x:control.bounds.midX,y:control.bounds.midY),to:window),with:nil),
                  target === control || target.isDescendant(of:control), !loading else { return false }
            if let list = control.ancestor(UIScrollView.self), list.isDragging || list.isDecelerating { return false }
            return number(control,"isEnabled")?.boolValue != false &&
            number(model,"enabled")?.boolValue != false &&
            number(model,"userInteractionEnabled")?.boolValue != false &&
            !["grayOut","switchDisabled","fakeDisable","disableUserInteraction"].contains { yes(model,$0) }
        }
        @MainActor init?(_ cell: UIView) {
            guard cell.displayed else { return nil }
            let vm: NSObject?
            var toggle: NSObject?
            if matches(cell,"PNSSwitchCell") {
                vm = obj(cell,"viewModel")
                guard matches(vm,"PNSSwitchCellViewModel") else { return nil }
                toggle = obj(cell,"toggle")
                stateKey = "isOn"
            } else if matches(cell,"TTKPrivacySettingSwitchTableViewCell") {
                vm = obj(cell,"model")
                guard matches(vm,"TTKPrivacySettingSwitchItemModel") else { return nil }
                toggle = obj(cell,"toggle")
                stateKey = "isOn"
            } else if matches(cell,"AWESettingsCollectionViewCell") || matches(cell,"TTKSettingsCollectionViewCell") {
                vm = obj(cell,"itemModel")
                guard matches(vm,"AWESettingItemModel") else { return nil }
                let content = obj(cell,"settingsContentView") ?? obj(cell,"tuxConatinerView")
                toggle = obj(content,"toggle")
                stateKey = "isSwitchOn"
            } else { return nil }
            guard let vm, let control = toggle as? UIView, (matches(control,"TUXToggle") || control is UISwitch),
                  control.isDescendant(of:cell),
                  let title = string(vm,"title") ?? (obj(vm,"attributedTitle") as? NSAttributedString)?.string else { return nil }
            let page = obj(cell.presenter,"viewModel")
            let context = string(page,"pageTitle") ?? string(page,"viewTitle") ?? cell.presenter?.navigationItem.title ?? cell.presenter?.title
            let detail = string(vm,"subtitle") ?? string(vm,"subTitle") ??
                (obj(vm,"attributedSubtitle") as? NSAttributedString)?.string ?? (obj(vm,"attributeSubTitle") as? NSAttributedString)?.string
            guard let key = PrivacyControl.recognize(title,page:context,subtitle:detail) else { return nil }
            self.key = key
            self.model = vm
            self.control = control
        }
    }

    static func visit(_ cell: UIView) { shared.review(cell,attempt:0) }
    private func review(_ cell: UIView,attempt: Int) {
        let c = Model.shared.config
        guard c[.ghost], !c.wantsPrivacy.isEmpty, UIApplication.shared.applicationState == .active,
              let row = Row(cell), !Set(row.key.required).isDisjoint(with:c.wantsPrivacy) else { return }
        let key = row.key
        let state = row.state
        if state == false, !row.loading { record(key,.off); return }
        guard key.requested(in:c) else { record(key,.combined); return }
        guard state == true, row.available else {
            if attempt < 3 {
                if row.loading { record(key,.busy) }
                retry(cell,row:row,attempt:attempt+1,delay:attempt == 0 ? 0.4:0.85)
            } else { record(key,.unavailable) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let prior = lastAttempt[key], now-prior < 20 {
            if now-prior > 1 { record(key,.on) }
            return
        }
        lastAttempt[key] = now
        record(key,.busy)
        let toggle = row.control
        let accepted: Bool
        if let toggle = toggle as? UISwitch, toggle.allControlEvents.contains(.valueChanged) {
            toggle.setOn(false,animated:true)
            toggle.sendActions(for:.valueChanged)
            accepted = true
        } else {
            accepted = toggle.accessibilityActivate()
        }
        if !accepted { record(key,.on) }
        retry(cell,row:row,attempt:1,delay:1.45)
    }
    private func retry(_ cell: UIView,row: Row,attempt: Int,delay: Double) {
        let revision = generation
        let key = row.key
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak cell,weak model = row.model] in
            guard self.generation == revision else { return }
            guard let cell, let model, UIApplication.shared.applicationState == .active,
                  let current = Row(cell), current.model === model, current.key == key else {
                if key.required.contains(where:{ self.marks[$0] == .busy }) { self.record(key,.pending) }
                return
            }
            self.review(cell,attempt:attempt)
        }
    }

    private static func items(_ screen: UIViewController,_ list: UICollectionView) -> [IndexPath:String] {
        let sections = obj(obj(screen,"viewModel"),"sectionViewModelsArray") as? [NSObject] ?? []
        var entries: [IndexPath:String] = [:]
        func title(_ item: NSObject?) -> String? {
            guard matches(item,"AWESettingItemModel"), let title = string(item,"title") else { return nil }
            return PrivacyControl.label(title)
        }
        if sections.count == list.numberOfSections {
            for (s,section) in sections.enumerated() {
                let models = obj(section,"modelsArray") ?? obj(obj(section,"section"),"itemArray") ?? obj(section,"itemArray")
                guard let models = models as? [NSObject], models.count == list.numberOfItems(inSection:s) else { continue }
                for (i,item) in models.enumerated() {
                    entries[IndexPath(item:i,section:s)] = title(item)
                }
            }
        }
        for path in list.indexPathsForVisibleItems {
            entries[path] = title(obj(list.cellForItem(at:path),"itemModel"))
        }
        return entries
    }

    static var splitViewers: Bool {
        guard let screen = Host.instance.settingsController, let list = obj(screen,"collectionView") as? UICollectionView else { return false }
        let titles = Set(items(screen,list).values)
        return titles.isDisjoint(with:PrivacyControl.viewers.sections)
            && !titles.isDisjoint(with:PrivacyControl.profiles.sections) && !titles.isDisjoint(with:PrivacyControl.posts.sections)
    }

    // Only navigate after an explicit tap in JerkTok. Resolve the visible
    // localized title again after dismissing our sheet, never hard-code indexes.
    static func navigate(_ key: PrivacyControl) {
        let host = Host.instance
        let guide: String
        switch key {
        case .read: guide = tr("Откройте «Личные сообщения» в настройках TikTok","Open Direct messages in TikTok settings")
        case .active: guide = tr("Откройте «Конфиденциальность» в настройках TikTok","Open Privacy in TikTok settings")
        case .profiles: guide = tr("Откройте «Просмотры профиля» или «Зрители»","Open Profile views or Viewers")
        case .posts: guide = tr("Откройте «Просмотры публикаций» или «Зрители»","Open Post views or Viewers")
        case .viewers: guide = tr("Откройте «Зрители» или «Просмотры»","Open Viewers or Views")
        }
        guard let screen = host.settingsController, let presented = host.presented,
              let source = presented.presentingViewController, !presented.isBeingDismissed,
              source === screen || source === screen.navigationController || source === screen.parent,
              screen.navigationController?.visibleViewController == nil || screen.navigationController?.visibleViewController === screen,
              let list = obj(screen,"collectionView") as? UICollectionView else {
            Notice.show(guide,in:host.presented?.viewIfLoaded)
            return
        }
        presented.dismiss(animated:true) { [weak screen,weak list] in
            guard let screen, let list, list.displayed, list.window?.isKeyWindow == true else { Notice.show(guide); return }
            let titles = items(screen,list)
            let candidates = titles.compactMap { path,title -> (IndexPath,Int)? in
                guard let priority = key.sections.firstIndex(of:title) else { return nil }
                return (path,priority)
            }.sorted { $0.1 < $1.1 }
            guard let path = candidates.first?.0, path.section < list.numberOfSections,
                  path.item < list.numberOfItems(inSection:path.section) else { Notice.show(guide,in:list); return }
            list.scrollToItem(at:path,at:.centeredVertically,animated:false)
            list.layoutIfNeeded()
            guard let cell = list.cellForItem(at:path), let model = obj(cell,"itemModel"), cell.displayed,
                  titles[path] == PrivacyControl.label(string(model,"title") ?? ""),
                  !yes(model,"fakeDisable"), !yes(model,"disableUserInteraction"), !yes(model,"isCellLoading") else {
                Notice.show(guide,in:list)
                return
            }
            // A direct setting can be a switch, not a link. Selecting it as a
            // navigation row could turn a previously disabled option back on.
            if Row(cell) != nil { visit(cell); return }
            guard !yes(model,"isSwitchOn"), !yes(model,"switchDisabled"), obj(model,"switchChangedBlock") == nil,
                  let delegate = list.delegate, delegate.collectionView?(list,shouldSelectItemAt:path) != false,
                  delegate.responds(to:#selector(UICollectionViewDelegate.collectionView(_:didSelectItemAt:))) else {
                Notice.show(guide,in:list)
                return
            }
            delegate.collectionView?(list,didSelectItemAt:path)
        }
    }
}

struct PrivacyView: View {
    @ObservedObject var model = Model.shared
    @ObservedObject var status = Privacy.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    private func icon(_ flag: Flag) -> String {
        switch flag {
        case .profiles: return "person.crop.circle"
        case .posts: return "play.rectangle"
        case .active: return "circle.fill"
        default: return "bubble.left"
        }
    }
    private func hint(_ f: Flag) -> String {
        if model.config[f] {
            switch status.marks[f] ?? .pending {
            case .off: return tr("В последний раз переключатель был выключен","Last seen switched off")
            case .busy: return tr("Проверяем переключатель…","Checking the switch…")
            case .pending: break
            case .on: return tr("Остался включён. Проверьте в TikTok.","Still on. Check in TikTok.")
            case .combined: return tr("Для общего переключателя выберите оба пункта","Select both options for a combined switch")
            case .unavailable: return tr("Переключатель недоступен","Switch unavailable")
            }
        }
        switch f {
        case .profiles: return tr("Посещения чужих профилей","Visits to other profiles")
        case .posts: return tr("Просмотры чужих публикаций","Views of other people’s posts")
        case .active: return tr("Когда вы в сети или недавно были в приложении","When you’re active or were last online")
        default: return tr("Отметка «Прочитано» в переписке","Read receipts in direct messages")
        }
    }
    var body: some View {
        let enabled = model.config[.ghost]
        SettingsPage {
            Card {
                SettingLine(.ghost,symbol:"eye.slash.fill",hint:tr("Выключает выбранные переключатели, когда вы открываете их в TikTok.","Turns off selected switches when you open them in TikTok."))
            }
            if enabled {
                Card(tr("Что отключать","What to turn off")) {
                    ForEach([Flag.profiles,.posts,.active,.read],id:\.self) { f in
                        SettingLine(f,symbol:icon(f),hint:hint(f))
                        if f != .read { Divider() }
                    }
                }
                if !model.config.wantsPrivacy.isEmpty {
                    Card(tr("Откройте раздел TikTok","Open TikTok settings")) {
                        let requested = model.config.wantsPrivacy
                        let confirmed = requested.filter { status.marks[$0] == .off }.count
                        HStack(spacing:10) {
                            Image(systemName:confirmed == requested.count ? "checkmark.circle.fill":"eye.slash")
                                .foregroundColor(confirmed == requested.count ? .green:.secondary)
                            Text(tr("При последней проверке выключено \(confirmed) из \(requested.count)",
                                    "Last seen off · \(confirmed) of \(requested.count)"))
                                .font(.subheadline).foregroundColor(.secondary)
                        }.padding(.vertical,12)
                        Divider()
                        if model.config[.profiles] && model.config[.posts] && !Privacy.splitViewers {
                            destination(.viewers,tr("Зрители и просмотры","Viewers and views"),"eye")
                        } else {
                            if model.config[.profiles] { destination(.profiles,tr("Просмотры профиля","Profile views"),"person.crop.circle") }
                            if model.config[.posts] { destination(.posts,tr("Просмотры публикаций","Post views"),"play.rectangle") }
                        }
                        if model.config[.active] { destination(.active,tr("Конфиденциальность","Privacy"),"lock") }
                        if model.config[.read] { destination(.read,tr("Личные сообщения","Direct messages"),"paperplane") }
                    }
                }
                Note(tr("Если у профиля и публикаций общий переключатель, выберите оба пункта. Лайки и комментарии всё ещё видны.",
                        "If profile and post views share a switch, select both. Likes and comments remain visible."))
            }
            Card(tr("Что важно знать","Good to know")) {
                Text(tr("Выключение режима сохраняет выбор и оставляет настройки аккаунта как есть. Если отключить просмотр профиля, вы тоже не увидите своих посетителей.",
                        "Turning off Ghost Mode keeps your choices and leaves the account settings as they are. Disabling profile views also hides your visitors from you."))
                    .font(.subheadline).fixedSize(horizontal:false,vertical:true).padding(.vertical,13)
                Divider()
                Text(tr("Истории, репосты, лента друзей и набор текста не скрываются этим режимом. Персональных исключений у этих переключателей нет.",
                        "This mode doesn’t hide Story views, reposts, Friends feed views or typing. These switches have no per-person exceptions."))
                    .font(.footnote).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true).padding(.vertical,13)
            }
        }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:model.config.wantsPrivacy)
        .animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:enabled)
    }
    private func destination(_ key: PrivacyControl,_ title: String,_ symbol: String) -> some View {
        Button { Privacy.navigate(key) } label: {
            HStack(spacing:12) {
                Image(systemName:symbol).frame(width:22)
                Text(title)
                Spacer()
                Image(systemName:"arrow.up.right").font(.footnote.weight(.semibold)).foregroundColor(.secondary)
            }.frame(minHeight:50).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("JerkTok.privacy.\(key.rawValue)")
    }
}
