import UIKit
import SwiftUI

@MainActor
final class Privacy: NSObject, ObservableObject {
    enum Status { case pending, off, busy, on, unavailable, combined }
    static let shared = Privacy()
    @Published private(set) var marks: [Flag:Status] = [:]
    private var lastAttempt: [PrivacyControl:TimeInterval] = [:]
    private var retries: [PrivacyControl:Int] = [:]
    private var previous: [Flag] = []
    private var generation = 0
    private struct Navigation {
        let destination: PrivacyControl
        let started: TimeInterval
        weak var from: UIViewController?
        weak var window: UIWindow?
    }
    private var navigation: Navigation?
    private var separatePages: Bool?
    private weak var settingsRoot: UIViewController?

    func sync(_ config: Settings) {
        let selection = config.wantsPrivacy
        guard selection != previous else { return }
        previous = selection
        let center = NotificationCenter.default
        center.removeObserver(self,name:UIApplication.willResignActiveNotification,object:nil)
        if !selection.isEmpty {
            center.addObserver(self,selector:#selector(interrupted),name:UIApplication.willResignActiveNotification,object:nil)
        }
        resetStatus()
    }
    @objc private func interrupted() {
        generation &+= 1
        retries.removeAll()
        navigation = nil
        if marks.values.contains(.busy) { marks = marks.mapValues { $0 == .busy ? .pending:$0 } }
    }
    // A fresh settings controller may belong to another account. Display
    // confirmations and throttle repeated toggles only within the same visit.
    func bindSettings() {
        guard let screen = Host.instance.settingsController, settingsRoot !== screen else { return }
        settingsRoot = screen
        separatePages = nil
        resetStatus()
    }
    private func resetStatus() {
        generation &+= 1
        navigation = nil
        if !marks.isEmpty { marks = [:] }
        lastAttempt = [:]
        retries.removeAll()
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
            if (control as? UIControl)?.isTracking == true { return false }
            if let list = control.ancestor(UIScrollView.self), list.isTracking || list.isDragging || list.isDecelerating { return false }
            return number(control,"isEnabled")?.boolValue != false &&
            number(model,"enabled")?.boolValue != false &&
            number(model,"isEnable")?.boolValue != false &&
            number(model,"userInteractionEnabled")?.boolValue != false &&
            !["grayOut","switchDisabled","fakeDisable","disableUserInteraction","disableAccessory"].contains { yes(model,$0) }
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
                  control.isDescendant(of:cell), control.displayed,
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

    static func visit(_ cell: UIView) {
        shared.bindSettings()
        shared.review(cell,attempt:0)
    }
    private func review(_ cell: UIView,attempt: Int) {
        let c = Model.shared.config
        guard c[.ghost], !c.wantsPrivacy.isEmpty, UIApplication.shared.applicationState == .active,
              let row = Row(cell), !Set(row.key.required).isDisjoint(with:c.wantsPrivacy) else { return }
        let key = row.key
        let state = row.state
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = lastAttempt[key].map { now-$0 }
        if state == false, !row.loading {
            // An optimistic off state can be rolled back by TikTok. Preserve
            // one check after the animation even if the row is rebound.
            if let elapsed, elapsed < 1 { retry(cell,row:row,attempt:1,delay:1.45-elapsed) }
            else { retries[key,default:0] &+= 1 }
            record(key,.off)
            return
        }
        guard key.requested(in:c) else {
            retries[key,default:0] &+= 1
            record(key,.combined)
            return
        }
        guard state == true, row.available else {
            if attempt < 3 {
                if row.loading { record(key,.busy) }
                retry(cell,row:row,attempt:attempt+1,delay:attempt == 0 ? 0.4:0.85)
            } else { record(key,.unavailable) }
            return
        }
        if let elapsed, elapsed < 20 {
            if elapsed >= 1 { record(key,.on) }
            else { retry(cell,row:row,attempt:1,delay:1.45-elapsed) }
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
        // The page and the cell both report display. A delayed check from a
        // recycled cell must not update a newer switch or reset its status.
        retries[key,default:0] &+= 1
        let visit = retries[key]
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak cell,weak model = row.model,weak control = row.control,weak window = cell.window] in
            guard self.generation == revision, self.retries[key] == visit else { return }
            guard let cell, let model, let control, let window, cell.window === window,
                  UIApplication.shared.applicationState == .active,
                  let current = Row(cell), current.control === control, current.model === model, current.key == key else {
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
        if let separate = shared.separatePages { return separate }
        guard let screen = Host.instance.settingsController, let list = obj(screen,"collectionView") as? UICollectionView else { return false }
        let titles = Set(items(screen,list).values)
        return titles.isDisjoint(with:PrivacyControl.viewers.sections)
            && !titles.isDisjoint(with:PrivacyControl.profiles.sections) && !titles.isDisjoint(with:PrivacyControl.posts.sections)
    }

    // Continue only the user's most recent tap and only one level into the
    // same navigation stack. A missing, ambiguous or stale row is left alone.
    static func continueNavigation(_ page: UIViewController,_ list: UITableView) {
        shared.bindSettings()
        let request = shared.navigation
        shared.navigation = nil
        guard let vm = obj(page,"viewModel"),
              let name = string(vm,"pageTitle") ?? page.navigationItem.title ?? page.title,
              PrivacyControl.privacyTitles.contains(PrivacyControl.label(name)),
              let adapter = obj(page,"tableViewAdaptor"),
              matches(adapter,"PNSTableViewAdaptor"), obj(adapter,"tableView") === list,
              let sections = obj(adapter,"sections") as? [NSObject],
              sections.count == list.numberOfSections, sections.count <= 64 else { return }
        var titles: [IndexPath:String] = [:]
        var models: [IndexPath:NSObject] = [:]
        for (index,section) in sections.enumerated() {
            guard let items = obj(section,"items") as? [NSObject],
                  items.count == list.numberOfRows(inSection:index), items.count <= 128 else { return }
            for (row,item) in items.enumerated() {
                guard matches(item,"PNSDisclosureCellViewModel") || matches(item,"PNSSwitchCellViewModel"),
                      let title = string(item,"title") else { continue }
                let path = IndexPath(row:row,section:index)
                titles[path] = PrivacyControl.label(title)
                models[path] = item
            }
        }
        let labels = Set(titles.values)
        let combined = !labels.isDisjoint(with:PrivacyControl.viewers.sections)
        let split = !combined && !labels.isDisjoint(with:PrivacyControl.profiles.sections)
            && !labels.isDisjoint(with:PrivacyControl.posts.sections)
        if combined || split { shared.separatePages = split }
        func target(_ key: PrivacyControl) -> IndexPath? {
            // The first tap on “Viewers” can reveal an older two-page layout.
            // Follow one selected destination only, never jump a second time.
            if split && key == .viewers {
                let first: PrivacyControl = shared.marks[.profiles] == .off && shared.marks[.posts] != .off ? .posts:.profiles
                return first.destination(in:titles,includeParent:false)
            }
            return key.destination(in:titles,includeParent:false)
        }
        guard let request, ProcessInfo.processInfo.systemUptime-request.started < 5,
              request.destination.requested(in:Model.shared.config), let prior = request.from,
              Host.instance.settingsController === prior,
              let nav = page.navigationController, nav.viewControllers.dropLast().last === prior,
              nav.visibleViewController === page, page.presentedViewController == nil,
              let window = request.window, window.isKeyWindow, list.window === window,
              list.displayed, !list.isTracking, !list.isDecelerating,
              UIApplication.shared.applicationState == .active,
              let path = target(request.destination),
              let model = models[path], !yes(model,"grayOut"),
              number(model,"userInteractionEnabled")?.boolValue != false else { return }
        list.scrollToRow(at:path,at:.middle,animated:false)
        list.layoutIfNeeded()
        guard let cell = list.cellForRow(at:path), cell.displayed, cell.isUserInteractionEnabled,
              obj(cell,"viewModel") === model,
              titles[path] == PrivacyControl.label(string(model,"title") ?? "") else { return }
        if matches(cell,"PNSSwitchCell") { visit(cell); return }
        guard matches(cell,"PNSDisclosureCell"), matches(model,"PNSDisclosureCellViewModel"),
              let delegate = list.delegate, delegate === adapter,
              delegate.responds(to:#selector(UITableViewDelegate.tableView(_:didSelectRowAt:))),
              delegate.tableView?(list,shouldHighlightRowAt:path) != false else { return }
        if delegate.responds(to:#selector(UITableViewDelegate.tableView(_:willSelectRowAt:))),
           delegate.tableView?(list,willSelectRowAt:path) != path { return }
        guard list.cellForRow(at:path) === cell, cell.displayed, obj(cell,"viewModel") === model else { return }
        delegate.tableView?(list,didSelectRowAt:path)
    }

    // Only navigate after an explicit tap in JerkTok. Resolve the visible
    // localized title again after dismissing our sheet, never hard-code indexes.
    static func navigate(_ key: PrivacyControl) {
        let host = Host.instance
        shared.bindSettings()
        shared.navigation = nil
        let guide: String
        switch key {
        case .read: guide = tr("Откройте «Личные сообщения» в настройках TikTok","Open Direct messages in TikTok settings")
        case .active: guide = tr("Откройте «Конфиденциальность» в настройках TikTok","Open Privacy in TikTok settings")
        case .profiles: guide = tr("Откройте «Просмотры профиля» или «Зрители»","Open Profile views or Viewers")
        case .posts: guide = tr("Откройте «Просмотры публикаций» или «Зрители»","Open Post views or Viewers")
        case .viewers: guide = tr("Откройте «Зрители» или «Просмотры»","Open Viewers or Views")
        }
        guard key.requested(in:Model.shared.config), UIApplication.shared.applicationState == .active,
              let screen = host.settingsController, let presented = host.presented,
              let source = presented.presentingViewController, !presented.isBeingDismissed,
              source === screen || source === screen.navigationController || source === screen.parent,
              screen.navigationController?.visibleViewController == nil || screen.navigationController?.visibleViewController === screen ||
                screen.navigationController?.visibleViewController === presented,
              let list = obj(screen,"collectionView") as? UICollectionView else {
            Notice.show(guide,in:host.presented?.viewIfLoaded)
            return
        }
        let revision = shared.generation
        presented.dismiss(animated:true) { [weak screen,weak list] in
            guard shared.generation == revision, key.requested(in:Model.shared.config),
                  UIApplication.shared.applicationState == .active, let screen, host.settingsController === screen,
                  !screen.isBeingDismissed, !screen.isMovingFromParent, screen.presentedViewController == nil,
                  screen.navigationController?.visibleViewController == nil || screen.navigationController?.visibleViewController === screen,
                  let list, obj(screen,"collectionView") === list, list.displayed, list.window?.isKeyWindow == true,
                  !list.isTracking, !list.isDecelerating else { return }
            let titles = items(screen,list)
            guard let path = key.destination(in:titles,includeParent:true), path.section < list.numberOfSections,
                  path.item < list.numberOfItems(inSection:path.section) else { Notice.show(guide,in:list); return }
            list.scrollToItem(at:path,at:.centeredVertically,animated:false)
            list.layoutIfNeeded()
            guard let cell = list.cellForItem(at:path), let model = obj(cell,"itemModel"), cell.displayed, cell.isUserInteractionEnabled,
                  titles[path] == PrivacyControl.label(string(model,"title") ?? ""),
                  number(model,"isEnable")?.boolValue != false,
                  !yes(model,"fakeDisable"), !yes(model,"disableUserInteraction"), !yes(model,"isCellLoading") else {
                Notice.show(guide,in:list)
                return
            }
            // A direct setting can be a switch, not a link. Selecting it as a
            // navigation row could turn a previously disabled option back on.
            if Row(cell) != nil { visit(cell); return }
            guard !yes(model,"isSwitchOn"), !yes(model,"switchDisabled"), JTSettingsLink(model),
                  !Visible.nodes(cell,budget:64).contains(where:{ $0 is UISwitch || matches($0,"TUXToggle") }),
                  let delegate = list.delegate, delegate.collectionView?(list,shouldSelectItemAt:path) != false,
                  delegate.responds(to:#selector(UICollectionViewDelegate.collectionView(_:didSelectItemAt:))) else {
                Notice.show(guide,in:list)
                return
            }
            guard shared.generation == revision, list.cellForItem(at:path) === cell, cell.displayed,
                  obj(cell,"itemModel") === model, list.window?.isKeyWindow == true else { return }
            if let title = titles[path], PrivacyControl.privacyTitles.contains(title) {
                shared.navigation = Navigation(destination:key,started:ProcessInfo.processInfo.systemUptime,
                                               from:screen,window:list.window)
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
    private var modeHint: String {
        if !model.config[.ghost] {
            if [Flag.profiles,.posts,.active,.read].contains(where:{ model.config[$0] }) {
                return tr("Выбор сохранён. Включите режим, чтобы перейти к настройкам TikTok.",
                          "Your choices are saved. Turn on Ghost Mode to open the relevant TikTok settings.")
            }
            return tr("Сначала выберите, что скрывать. Когда будете готовы, включите режим.",
                      "Choose what to hide below. Turn on Ghost Mode when you’re ready.")
        }
        if model.config.wantsPrivacy.isEmpty {
            return tr("Пока ничего не выбрано. Отметьте хотя бы один пункт ниже.",
                      "Nothing selected yet. Choose at least one setting below.")
        }
        return tr("JerkTok выключает выбранные настройки, когда вы открываете их в TikTok.",
                  "JerkTok turns off the selected settings when you open them in TikTok.")
    }
    private func hint(_ f: Flag) -> String {
        if model.config[.ghost] && model.config[f] {
            switch status.marks[f] ?? .pending {
            case .off: return tr("Выключено в TikTok при последней проверке","Off in TikTok at last check")
            case .busy: return tr("Проверяем переключатель…","Checking the switch…")
            case .pending: break
            case .on: return tr("Всё ещё включено. Проверьте в TikTok.","Still on. Check in TikTok.")
            case .combined: return tr("Для общего переключателя выберите оба пункта","Select both options for a combined switch")
            case .unavailable: return tr("Переключатель недоступен в TikTok","Switch unavailable in TikTok")
            }
        }
        switch f {
        case .profiles: return tr("Посещения чужих профилей","Visits to other profiles")
        case .posts: return tr("Просмотры чужих публикаций","Views of other people’s posts")
        case .active: return tr("Когда вы в сети или недавно были в приложении","When you’re active or were last online")
        default: return tr("Отметка «Прочитано» в переписке","Read receipts in direct messages")
        }
    }
    private func summary(_ requested: [Flag]) -> String {
        let marks = requested.compactMap { status.marks[$0] }
        let total = requested.count
        let off = marks.filter { $0 == .off }.count
        if marks.contains(.busy) {
            return tr("Проверяем настройки TikTok…","Checking TikTok settings…")
        }
        if marks.isEmpty || marks.allSatisfy({ $0 == .pending }) {
            return tr("Откройте каждый раздел ниже и проверьте переключатели.","Open each section below and check the switches.")
        }
        if marks.contains(.combined) {
            return tr("В TikTok один переключатель для профиля и публикаций. Выберите оба пункта.",
                      "TikTok uses one switch for profile and post views. Select both options.")
        }
        if off == total {
            return tr("При последней проверке все выбранные настройки были выключены.","All selected settings were off at last check.")
        }
        return tr("Проверено и выключено \(off) из \(total). Проверьте остальные пункты.","\(off) of \(total) confirmed off. Check the remaining settings.")
    }
    var body: some View {
        let enabled = model.config[.ghost]
        SettingsPage {
            Card {
                SettingLine(.ghost,symbol:"eye.slash.fill",hint:modeHint)
            }
            Card(tr("Что отключить в TikTok","What to turn off in TikTok")) {
                ForEach([Flag.profiles,.posts,.active,.read],id:\.self) { f in
                    SettingLine(f,symbol:icon(f),hint:hint(f))
                    if f != .read { Divider() }
                }
            }
            if enabled {
                if !model.config.wantsPrivacy.isEmpty {
                    Card(tr("Применить в TikTok","Apply in TikTok")) {
                        let requested = model.config.wantsPrivacy
                        let confirmed = requested.filter { status.marks[$0] == .off }.count
                        HStack(spacing:10) {
                            Image(systemName:confirmed == requested.count ? "checkmark.circle.fill":"clock")
                                .foregroundColor(confirmed == requested.count ? .green:.secondary)
                                .accessibilityHidden(true)
                            Text(summary(requested))
                                .font(.subheadline).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true)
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
                if model.config[.profiles] || model.config[.posts] {
                    Note(tr("Если в TikTok общий переключатель для профиля и публикаций, выберите оба пункта. Отключив историю просмотров профиля, вы тоже не увидите своих посетителей.",
                            "If TikTok combines profile and post views, select both. Turning off profile view history also hides your visitors from you."))
                }
            }
            Card(tr("О режиме","About Ghost Mode")) {
                Text(tr("При выключении режима ваш выбор сохранится. Чтобы вернуть прежние настройки, включите их вручную в TikTok.",
                        "Turning off Ghost Mode keeps your choices. To restore your previous settings, turn them back on in TikTok."))
                    .tokFont(14).fixedSize(horizontal:false,vertical:true).padding(.vertical,13)
                Divider()
                Text(tr("Лайки, комментарии и набор текста остаются видны. Режим не скрывает просмотры историй, репостов и ленты друзей. Исключений для отдельных людей нет.",
                        "Likes, comments and typing stay visible. Ghost Mode doesn’t hide views of Stories, reposts or the Friends feed. Individual exceptions aren’t available."))
                    .tokFont(14).foregroundColor(TokPalette.detail).fixedSize(horizontal:false,vertical:true).padding(.vertical,13)
            }
        }.onAppear { status.bindSettings() }
        .animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:model.config.wantsPrivacy)
        .animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:enabled)
    }
    private func destination(_ key: PrivacyControl,_ title: String,_ symbol: String) -> some View {
        Button { Privacy.navigate(key) } label: {
            HStack(spacing:12) {
                Image(systemName:symbol).frame(width:22).accessibilityHidden(true)
                Text(title).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Image(systemName:"arrow.up.right").font(.footnote.weight(.semibold)).foregroundColor(.secondary).accessibilityHidden(true)
            }.frame(minHeight:50).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("JerkTok.privacy.\(key.rawValue)")
            .accessibilityHint(tr("Открыть настройки TikTok","Open TikTok settings"))
    }
}
