import UIKit
import SwiftUI

@MainActor
enum Confirmations {
    static var committed: Flag?
    static var active = false
    static func route(_ sender: NSObject,_ action: String,_ next: JTContinuation) {
        let c = Model.shared.config
        if action == "double" && c[.noDouble] { return }
        guard let flag = Flag(rawValue:action == "double" ? "likeVideo":action),
              flag != committed, c[flag] else { next.resume(); return }
        let post = Host.instance.post
        let postID = string(obj(post,"model"),"itemID")
        func subject() -> NSObject? {
            switch flag {
            case .likeVideo,.favorite: return obj(post,"model")
            case .likeComment: return obj(sender,"commentModel") ?? obj(sender,"comment")
            case .follow,.unfollow: return obj(sender,"user")
            default: return nil
            }
        }
        let model = subject()
        if ((flag == .likeVideo || flag == .likeComment) && yes(model,"userDigged"))
            || (flag == .favorite && yes(model,"userFavorited")) { next.resume(); return }
        guard !active, let vc = Host.instance.top, !(vc is UIAlertController),
              !vc.isBeingDismissed, vc.viewIfLoaded?.window != nil else { return }
        active = true
        let alert = UIAlertController(title:flag.title + "?",message:nil,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:tr("Отмена","Cancel"),style:.cancel) { _ in active = false })
        alert.addAction(UIAlertAction(title:tr("Подтвердить","Confirm"),style:.default) { [weak vc] _ in
            active = false
            guard vc?.viewIfLoaded?.window != nil, Model.shared.config[flag], subject() === model else { return }
            if let v = sender as? UIView, !v.displayed { return }
            if [.likeVideo,.favorite,.repost].contains(flag), let postID,
               string(obj(Host.instance.post,"model"),"itemID") != postID { return }
            committed = flag
            defer { committed = nil }
            next.resume()
        })
        vc.present(alert,animated:true)
    }
}

final class Privacy: ObservableObject {
    static let shared = Privacy()
    @Published var observed = Set<Flag>()
    @Published var tried = Set<Flag>()
    static let names: [Flag:Set<String>] = [
        .profiles:["история просмотров профиля","profile view history","profile views","просмотры профиля"],
        .posts:["история просмотров публикаций","post view history","post views","просмотры публикаций"],
        .active:["статус активности","activity status","сетевой статус","статус в сети"],
        .read:["статус прочтения","read status","read receipts","отчеты о прочтении","отчёты о прочтении","статус прочтения сообщений"]
    ]
    private var lastAttempt: [Flag:Date] = [:]
    static func visit(_ view: UIView) {
        let policy = shared
        guard let vm = obj(view,"viewModel"), matches(vm,"PNSSwitchCellViewModel"),
              let title = string(vm,"title") ?? (obj(vm,"attributedTitle") as? NSAttributedString)?.string,
              let flag = names.first(where:{$0.value.contains(normal(title))})?.key,
              Model.shared.config.wantsPrivacy.contains(flag), view.displayed,
              let toggle = obj(view,"toggle") as? UIView, toggle.isUserInteractionEnabled,
              toggle.displayed, number(toggle,"isEnabled")?.boolValue != false,
              number(vm,"enabled")?.boolValue != false,
              let on = (number(toggle,"on") ?? number(toggle,"isOn"))?.boolValue,
              number(vm,"isOn")?.boolValue == on else { return }
        guard on else { policy.observed.insert(flag); return }
        policy.observed.remove(flag)
        if let previous = policy.lastAttempt[flag], Date().timeIntervalSince(previous) < 20 { return }
        guard matches(toggle,"TUXToggle") || toggle is UISwitch else { return }
        policy.lastAttempt[flag] = Date()
        policy.tried.insert(flag)
        if let control = toggle as? UISwitch, control.allControlEvents.contains(.valueChanged) {
            control.setOn(false,animated:true)
            control.sendActions(for:.valueChanged)
        } else { _ = toggle.accessibilityActivate() }
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak toggle, weak view, weak vm] in
            guard let vm, let view, view.displayed, obj(view,"viewModel") === vm,
                  (number(toggle,"on") ?? number(toggle,"isOn"))?.boolValue == false, number(vm,"isOn")?.boolValue == false else { return }
            policy.observed.insert(flag)
        }
    }
}

struct PrivacyView: View {
    @ObservedObject var model = Model.shared
    @ObservedObject var status = Privacy.shared
    var body: some View {
        SettingsPage {
            Card {
                SettingLine(.ghost,symbol:"hand.raised")
            }
            if model.config[.ghost] {
                Card(tr("Выключать в TikTok","Turn off in TikTok")) {
                    ForEach([Flag.profiles,.posts,.active,.read],id:\.self) { f in
                        SettingLine(f,hint:!model.config[f] ? nil : status.observed.contains(f)
                          ? tr("На экране выключено","Observed off")
                          : status.tried.contains(f) ? tr("Ожидает проверки","Awaiting verification")
                          : tr("При открытии настройки TikTok","When the TikTok setting opens"))
                    }
                }
            }
            Note(tr("Применяется при открытии соответствующего раздела конфиденциальности в TikTok. Отключение режима сохраняет выбор и оставляет настройки аккаунта без изменений.",
                    "Applies when the corresponding TikTok privacy page opens. Turning off Ghost Mode keeps your choices and leaves the account settings as they are."))
        }.animation(.easeInOut(duration:0.23),value:model.config[.ghost])
    }
}
