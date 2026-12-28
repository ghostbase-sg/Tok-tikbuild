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
        var state: Bool? {
            guard let actual = (number(control,"on") ?? number(control,"isOn"))?.boolValue,
                  number(model,stateKey)?.boolValue == actual else { return nil }
            return actual
        }
        var available: Bool {
            control.isUserInteractionEnabled && control.displayed &&
            number(control,"isEnabled")?.boolValue != false &&
            number(model,"enabled")?.boolValue != false &&
            number(model,"userInteractionEnabled")?.boolValue != false &&
            !["grayOut","isLoading","switchDisabled","fakeDisable","disableUserInteraction","isCellLoading"].contains { yes(model,$0) } &&
            !["loading","isAnimating","isDeferring","isUserInteracting"].contains { yes(control,$0) }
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
            let detail = string(vm,"subtitle") ?? string(vm,"subTitle") ?? (obj(vm,"attributedSubtitle") as? NSAttributedString)?.string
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
        if row.state == false { record(key,.off); return }
        guard key.requested(in:c) else { record(key,.combined); return }
        guard row.state == true, row.available else {
            record(key,.unavailable)
            if attempt < 2 { retry(cell,row:row,attempt:attempt+1,delay:0.45) }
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
        retry(cell,row:row,attempt:2,delay:1.45)
    }
    private func retry(_ cell: UIView,row: Row,attempt: Int,delay: Double) {
        let revision = generation
        let key = row.key
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak cell,weak model = row.model] in
            guard self.generation == revision else { return }
            guard let cell, let model, let current = Row(cell), current.model === model, current.key == key else {
                if key.required.contains(where:{ self.marks[$0] == .busy }) { self.record(key,.pending) }
                return
            }
            self.review(cell,attempt:attempt)
        }
    }

    // Only navigate after an explicit tap in JerkTok. Resolve the visible
    // localized title again after dismissing our sheet, never hard-code indexes.
    static func navigate(_ key: PrivacyControl) {
        let host = Host.instance
        guard let screen = host.settingsController, let presented = host.presented,
              let list = obj(screen,"collectionView") as? UICollectionView else { return }
        presented.dismiss(animated:true) { [weak screen,weak list] in
            guard let screen, let list, list.displayed else { return }
            let sections = obj(obj(screen,"viewModel"),"sectionViewModelsArray") as? [NSObject] ?? []
            var paths: [IndexPath] = []
            if sections.count == list.numberOfSections {
                for (s,section) in sections.enumerated() {
                    guard let items = obj(section,"itemArray") as? [NSObject], items.count == list.numberOfItems(inSection:s) else { continue }
                    for (n,item) in items.enumerated() where matches(item,"AWESettingItemModel") &&
                        key.sections.contains(PrivacyControl.label(string(item,"title") ?? "")) {
                        paths.append(IndexPath(item:n,section:s))
                    }
                }
            }
            let existing = list.indexPathsForVisibleItems.filter { path in
                key.sections.contains(PrivacyControl.label(string(obj(list.cellForItem(at:path),"itemModel"),"title") ?? ""))
            }
            let fallback = {
                Notice.show(key == .read ? tr("Откройте «Личные сообщения»","Open Direct messages"):
                    (key == .active ? tr("Откройте «Конфиденциальность»","Open Privacy"):tr("Откройте «Зрители» или «Просмотры»","Open Viewers or Views")),in:list)
            }
            guard let path = existing.first ?? paths.first else { fallback(); return }
            list.scrollToItem(at:path,at:.centeredVertically,animated:false)
            list.layoutIfNeeded()
            guard let cell = list.cellForItem(at:path), let model = obj(cell,"itemModel"), cell.displayed,
                  key.sections.contains(PrivacyControl.label(string(model,"title") ?? "")),
                  !yes(model,"fakeDisable"), !yes(model,"disableUserInteraction"), !yes(model,"isCellLoading"),
                  let delegate = list.delegate, delegate.collectionView?(list,shouldSelectItemAt:path) != false,
                  delegate.responds(to:#selector(UICollectionViewDelegate.collectionView(_:didSelectItemAt:))) else { fallback(); return }
            delegate.collectionView?(list,didSelectItemAt:path)
        }
    }
}

struct PrivacyView: View {
    @ObservedObject var model = Model.shared
    @ObservedObject var status = Privacy.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion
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
                        SettingLine(f,hint:hint(f))
                        if f != .read { Divider() }
                    }
                }
                if !model.config.wantsPrivacy.isEmpty {
                    Card(tr("Откройте раздел TikTok","Open TikTok settings")) {
                        if model.config[.profiles] || model.config[.posts] {
                            destination(.viewers,tr("Зрители и просмотры","Viewers and views"),"eye")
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
        Button {
            if Host.instance.settingsController != nil { Privacy.navigate(key) }
            else { Notice.show(tr("Перейдите в настройки TikTok и выберите нужный раздел.","Open this section in TikTok settings.")) }
        } label: {
            HStack(spacing:12) {
                Image(systemName:symbol).frame(width:22)
                Text(title)
                Spacer()
                Image(systemName:"arrow.up.right").font(.footnote.weight(.semibold)).foregroundColor(.secondary)
            }.frame(minHeight:50).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
