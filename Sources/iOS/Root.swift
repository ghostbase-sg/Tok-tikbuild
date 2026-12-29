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
            if #available(iOS 26,*) {
                screen.toolbar {
                    leading.sharedBackgroundVisibility(.hidden)
                    heading
                    trailing.sharedBackgroundVisibility(.hidden)
                }
            } else {
                screen.toolbar { leading; heading; trailing }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale,Locale(identifier:model.ru ? "ru":"en"))
        .tint(model.config.readableTint)
    }
    private var screen: some View {
        SwiftUI.Group {
            if let page { page.page() } else { MainPage(query:$query,searching:$searching) }
        }
        .navigationTitle(page?.title ?? "JerkTok")
        .navigationBarTitleDisplayMode(.inline)
    }
    private var leading: some ToolbarContent {
        ToolbarItem(placement:.navigationBarLeading) {
            Button(action:back) {
                Image(systemName:"chevron.left").font(.system(size:19,weight:.medium))
                    .foregroundColor(.primary).frame(width:44,height:44,alignment:.leading)
                    .contentShape(Rectangle())
            }.accessibilityLabel(inSearch ? tr("Закрыть поиск","Close search"):tr("Назад","Back"))
        }
    }
    private var heading: some ToolbarContent {
        ToolbarItem(placement:.principal) {
            Text(page?.title ?? "JerkTok").tokFont(17,weight:680)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityAddTraits(.isHeader)
        }
    }
    private var trailing: some ToolbarContent {
        ToolbarItem(placement:.navigationBarTrailing) {
            if page == nil && !inSearch {
                NavigationLink { PinSettings() } label: {
                    Image(systemName:model.config.pinned?.isEmpty == false ? "pin.fill":"pin")
                        .font(.system(size:18,weight:.regular)).foregroundColor(.primary)
                        .frame(width:44,height:44,alignment:.trailing).contentShape(Rectangle())
                }.accessibilityLabel(tr("Быстрый доступ","Quick access"))
            }
        }
    }
}

struct PanelScreen: View {
    @ObservedObject var model = Model.shared
    let panel: Panel
    var target: String? = nil
    var match: SearchEntry? = nil
    var body: some View {
        panel.page()
            // A search result may first expose a prerequisite. Re-evaluate the
            // destination here when the user turns that parent switch on.
            .environment(\.settingsTarget,match?.target(model.config) ?? target)
            .navigationTitle(panel.title)
            .navigationBarTitleDisplayMode(.inline)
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
                            SettingLine(flag,symbol:"pin.fill",title:flag.quickLabel)
                        }
                    }
                }
                list(tr("Основное","General"),[.privacy,.media,.inbox,.confirm])
                list(tr("Контент и оформление","Content and display"),[.feed,.discussion,.player,.overlays,.look])
                list(tr("Другое","Other"),[.links,.prefs])
                VStack(spacing:7) {
                    Text("JerkTok 1.0.0  ·  " + tr("Сборка 5","Build 5"))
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
        case .look: return c[.dock] && c[.glass] ? "Liquid Glass":(c[.oled] ? "OLED":nil)
        case .discussion:
            guard c.opacity < 1 else { return nil }
            let percent = Int(((1-c.opacity)*100).rounded())
            return tr("Прозрачность \(percent)%","\(percent)% transparent")
        default: return nil
        }
    }
}
