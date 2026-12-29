import SwiftUI

struct Root: View {
    @ObservedObject var model = Model.shared
    @Environment(\.dismiss) var dismiss
    let page: Panel?
    @State private var query:String
    @FocusState private var searching:Bool
    init(page:Panel? = nil,initialQuery:String = "") {
        self.page = page
        _query = State(initialValue:initialQuery)
    }
    private var inSearch:Bool { page == nil && (searching || !query.isEmpty) }
    private func back() {
        if inSearch {
            searching = false
            query = ""
        } else { dismiss() }
    }
    var body: some View {
        NavigationView {
            SwiftUI.Group {
                if let page { page.page() } else { MainPage(query:$query,searching:$searching) }
            }
            .settingsHeader(page?.title ?? "JerkTok",version:page == nil,back:back,
                            backTitle:inSearch ? tr("Закрыть поиск","Close search"):nil) {
                if page == nil && !inSearch {
                    NavigationLink { PinSettings() } label: {
                        Image(systemName:model.config.pinned?.isEmpty == false ? "pin.fill":"pin")
                            .font(.system(size:18,weight:.regular)).foregroundColor(.primary)
                            .frame(width:44,height:44,alignment:.trailing).contentShape(Rectangle())
                    }.buttonStyle(RowPress()).accessibilityLabel(tr("Быстрый доступ","Quick access"))
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale,Locale(identifier:model.ru ? "ru":"en"))
        .tint(model.config.readableTint)
    }
}

struct PanelScreen: View {
    let panel: Panel
    var target: String? = nil
    var match: SearchEntry? = nil
    var body: some View {
        panel.page()
            .environment(\.settingsTarget,match?.key ?? target)
            .settingsHeader(panel.title)
    }
}

private struct MainPage: View {
    @ObservedObject var model = Model.shared
    @Binding var query:String
    @FocusState.Binding var searching:Bool
    @Environment(\.sizeCategory) var typeSize
    var body: some View {
        SettingsPage(search:query) {
            SearchLine(placeholder:tr("Поиск по настройкам","Search settings"),text:$query,focus:$searching)
            if normal(query).isEmpty {
                if let pinned = model.config.pinned?.filter(\.canPin), !pinned.isEmpty {
                    Card(tr("Быстрый доступ","Quick access")) {
                        ForEach(pinned,id:\.self) { flag in
                            if flag != pinned.first { Divider() }
                            VStack(alignment:.leading,spacing:0) {
                                SettingLine(flag,symbol:"pin.fill",title:flag.quickLabel)
                                if flag == .ghost && model.config[.ghost] {
                                    NavigationLink { PanelScreen(panel:.privacy) } label: {
                                        HStack {
                                            Text(model.config.wantsPrivacy.isEmpty ? tr("Что скрывать","Choose what to hide"):
                                                 tr("Применить в TikTok","Apply in TikTok"))
                                                .tokFont(14,weight:550).multilineTextAlignment(.leading)
                                            Spacer()
                                            NextArrow()
                                        }.frame(minHeight:44).contentShape(Rectangle())
                                    }.buttonStyle(RowPress())
                                }
                            }
                        }
                    }
                }
                list(tr("Видео и лента","Videos and feed"),[.media,.player,.discussion,.feed,.links])
                list(tr("Оформление","Appearance"),[.overlays,.header,.dock,.avatars,.look])
                list(tr("Приватность и общение","Privacy and chats"),[.privacy,.inbox,.confirm])
                list(tr("Настройки JerkTok","JerkTok settings"),[.prefs])
                VStack(spacing:7) {
                    Text(JTRelease.name + "  ·  " + tr("Сборка ","Build ") + JTRelease.build)
                        .tokFont(13,weight:490).monospacedDigit()
                    if model.config.pinned?.isEmpty != false {
                        Text(tr("Нажмите на булавку вверху, чтобы закрепить частые настройки.","Tap the pin at the top for quick access to your settings."))
                            .tokFont(13).multilineTextAlignment(.center)
                    }
                }.foregroundColor(.secondary).frame(maxWidth:.infinity)
            } else {
                SearchResults(query:query)
            }
        }
    }
    private func list(_ title: String,_ sections: [Panel]) -> some View {
        Card(title) {
            ForEach(sections,id:\.self) { section in
                NavigationLink { PanelScreen(panel:section) } label: {
                    HStack(spacing:12) {
                        Image(systemName:section.icon).font(.system(size:19,weight:.regular)).frame(width:22)
                            .accessibilityHidden(true)
                        VStack(alignment:.leading,spacing:4) {
                            Text(section.title).fixedSize(horizontal:false,vertical:true)
                            if typeSize.isAccessibilityCategory, let detail = detail(section) {
                                Text(detail).font(.footnote).foregroundColor(TokPalette.detail)
                            }
                        }.multilineTextAlignment(.leading).layoutPriority(1)
                        Spacer(minLength:0)
                        if !typeSize.isAccessibilityCategory, let detail = detail(section) {
                            Text(detail).tokFont(14).foregroundColor(TokPalette.detail)
                                .lineLimit(1).minimumScaleFactor(0.82)
                        }
                        NextArrow()
                    }
                    .foregroundColor(.primary).padding(.vertical,9).frame(minHeight:49).contentShape(Rectangle())
                }.buttonStyle(RowPress()).accessibilityIdentifier("JerkTok.panel."+section.rawValue)
            }
        }
    }
    private func detail(_ panel: Panel) -> String? {
        let c = model.config
        switch panel {
        case .privacy:
            guard c[.ghost] else { return tr("Выкл.","Off") }
            let count = c.wantsPrivacy.count
            return tr("Выбрано \(count) из 4","\(count) of 4 selected")
        case .media: return (c.saveTo ?? .photos).title
        case .player: return PostTools.speedTitle(c.speed)
        case .prefs: return c.language == .auto ? tr("Авто","Auto"):c.language.rawValue.uppercased()
        case .confirm:
            let count = panel.flags.filter { c[$0] }.count
            return count > 0 ? tr("\(count) из \(panel.flags.count)","\(count) of \(panel.flags.count)"):nil
        case .inbox: return c[.keepText] ? Flag.keepText.title:nil
        case .dock: return c[.dock] ? (c[.glass] ? "Liquid Glass":tr("Своя","Custom")):nil
        case .look: return c[.oled] ? "OLED":nil
        case .header: return c[.topTabs].isEmpty ? nil:tr("Скрыто \(c[.topTabs].count)","\(c[.topTabs].count) hidden")
        case .overlays:
            let count = panel.flags.filter { $0 != .focusMode && c[$0] }.count
            return count > 0 ? tr("Скрыто \(count)","\(count) hidden"):nil
        case .discussion:
            guard c.opacity < 1 else { return nil }
            let percent = Int(((1-c.opacity)*100).rounded())
            return tr("Прозрачность \(percent)%","\(percent)% transparent")
        default: return nil
        }
    }
}
