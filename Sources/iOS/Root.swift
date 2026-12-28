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
            .navigationTitle(page?.title ?? "JerkTok")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.navigationBarLeading) {
                    Button(action:back) {
                        Image(systemName:"chevron.left").font(.system(size:18,weight:.semibold)).foregroundColor(.primary)
                    }.accessibilityLabel(inSearch ? tr("Закрыть поиск","Close search"):tr("Назад","Back"))
                }
                ToolbarItem(placement:.principal) {
                    if let page {
                        Text(page.title).tokFont(17,weight:650).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        HStack(spacing:6) {
                            Signature().frame(width:22,height:23).accessibilityHidden(true)
                            Text("JerkTok").tokFont(18,weight:730).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }.accessibilityAddTraits(.isHeader)
                    }
                }
                ToolbarItem(placement:.navigationBarTrailing) {
                    if page == nil {
                        NavigationLink { PinSettings() } label: {
                            Image(systemName:model.config.pinned?.isEmpty == false ? "pin.fill":"pin")
                                .font(.system(size:17,weight:.medium)).foregroundColor(.primary)
                        }.accessibilityLabel(tr("Быстрый доступ","Quick access"))
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale,Locale(identifier:model.ru ? "ru":"en"))
        .tint(model.config.readableTint)
    }
}

struct Signature: View {
    var body: some View {
        ZStack {
            Monogram().fill(TokPalette.ice).offset(x:-1,y:-0.8)
            Monogram().fill(TokPalette.coral).offset(x:1.2,y:0.9)
            Monogram().fill(Color.primary)
        }
    }
    struct Monogram: Shape {
        func path(in r: CGRect) -> Path {
            let w = r.width, h = r.height
            var p = Path()
            p.move(to:CGPoint(x:w*0.39,y:h*0.09))
            p.addLine(to:CGPoint(x:w*0.94,y:h*0.09))
            p.addLine(to:CGPoint(x:w*0.89,y:h*0.29))
            p.addLine(to:CGPoint(x:w*0.75,y:h*0.29))
            p.addLine(to:CGPoint(x:w*0.66,y:h*0.65))
            p.addCurve(to:CGPoint(x:w*0.08,y:h*0.78),control1:CGPoint(x:w*0.60,y:h*0.96),control2:CGPoint(x:w*0.25,y:h*1.04))
            p.addLine(to:CGPoint(x:w*0.238,y:h*0.64))
            p.addCurve(to:CGPoint(x:w*0.45,y:h*0.595),control1:CGPoint(x:w*0.32,y:h*0.75),control2:CGPoint(x:w*0.42,y:h*0.74))
            p.addLine(to:CGPoint(x:w*0.525,y:h*0.29))
            p.addLine(to:CGPoint(x:w*0.34,y:h*0.29))
            p.closeSubpath()
            return p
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
                featured
                if let pinned = model.config.pinned?.filter(\.canPin), !pinned.isEmpty {
                    Card(tr("Быстрый доступ","Quick access")) {
                        ForEach(pinned,id:\.self) { flag in
                            if flag != pinned.first { Divider() }
                            SettingLine(flag,symbol:"pin.fill",title:flag.quickLabel)
                        }
                    }
                }
                list(tr("Лента и общение","Feed and conversations"),[.feed,.discussion,.inbox,.confirm])
                list(tr("Просмотр","Viewing"),[.player,.overlays,.links])
                list(tr("Приложение","App"),[.look,.prefs])
                VStack(spacing:7) {
                    Text("JerkTok 1.0.0  ·  " + tr("Сборка 5","Build 5"))
                        .font(.footnote.weight(.medium)).monospacedDigit()
                    if model.config.pinned?.isEmpty != false {
                        Text(tr("Удерживайте переключатель, чтобы закрепить его здесь.","Hold a switch to pin it here."))
                            .font(.footnote).multilineTextAlignment(.center)
                    }
                }.foregroundColor(.secondary).frame(maxWidth:.infinity)
            } else {
                SearchResults(query:query)
            }
        }
    }
    @ViewBuilder private var featured: some View {
        if typeSize.isAccessibilityCategory || typeSize == .extraExtraExtraLarge || typeSize == .extraExtraLarge {
            VStack(spacing:10) { FeatureTile(panel:.privacy); FeatureTile(panel:.media) }
        } else {
            HStack(spacing:11) { FeatureTile(panel:.privacy); FeatureTile(panel:.media) }
        }
    }
    private func list(_ title: String,_ sections: [Panel]) -> some View {
        Card(title) {
            ForEach(sections,id:\.self) { section in
                if section != sections.first { Divider().padding(.leading,35) }
                NavigationLink { PanelScreen(panel:section) } label: {
                    HStack(spacing:13) {
                        Image(systemName:section.icon).font(.system(size:19,weight:.medium)).frame(width:22)
                            .accessibilityHidden(true)
                        VStack(alignment:.leading,spacing:4) {
                            Text(section.title).fixedSize(horizontal:false,vertical:true)
                            if typeSize.isAccessibilityCategory, let detail = detail(section) {
                                Text(detail).font(.footnote).foregroundColor(TokPalette.detail)
                            }
                        }.multilineTextAlignment(.leading).layoutPriority(1)
                        Spacer(minLength:0)
                        if !typeSize.isAccessibilityCategory, let detail = detail(section) {
                            Text(detail).font(.footnote).foregroundColor(.secondary)
                                .lineLimit(1).minimumScaleFactor(0.82)
                        }
                        NextArrow()
                    }
                    .foregroundColor(.primary).padding(.vertical,9).frame(minHeight:53).contentShape(Rectangle())
                }.buttonStyle(RowPress()).accessibilityIdentifier("JerkTok.panel."+section.rawValue)
            }
        }
    }
    private func detail(_ panel: Panel) -> String? {
        let c = model.config
        switch panel {
        case .player: return PostTools.speedTitle(c.speed)
        case .prefs: return c.language == .auto ? tr("Авто","Auto"):c.language.rawValue.uppercased()
        case .confirm: return "\(panel.flags.filter { c[$0] }.count) / \(panel.flags.count)"
        case .inbox: return c[.keepText] ? Flag.keepText.title:nil
        case .look: return c[.dock] && c[.glass] ? "Liquid Glass":(c[.oled] ? "OLED":nil)
        case .discussion: return c.opacity < 1 ? c.opacity.formatted(.percent):nil
        default: return nil
        }
    }
}

private struct FeatureTile: View {
    let panel: Panel
    @ObservedObject private var model = Model.shared
    @Environment(\.colorScheme) var scheme
    @Environment(\.sizeCategory) var typeSize
    private var ghost: Bool { panel == .privacy }
    private var symbol: some View {
        ZStack {
            Circle().fill(ghost ? TokPalette.ice.opacity(0.17):TokPalette.coral.opacity(0.12))
            Image(systemName:ghost ? (model.config[.ghost] ? "eye.slash.fill":"eye.slash"):"arrow.down.to.line")
                .font(.system(size:18,weight:.semibold))
                .foregroundColor(ghost ? TokPalette.ice:TokPalette.coral)
        }
        .frame(width:37,height:37)
    }
    private var detail: String {
        let c = model.config
        if ghost {
            if !c[.ghost] { return tr("Выключен","Off") }
            if c.wantsPrivacy.isEmpty { return tr("Выберите пункты","Choose options") }
            return tr("Выбрано — \(c.wantsPrivacy.count) из 4","\(c.wantsPrivacy.count) of 4 selected")
        }
        guard c.hasMedia else { return tr("Видео, фото, звук","Video, photos, audio") }
        return c.downloadDestination.title
    }
    var body: some View {
        NavigationLink { PanelScreen(panel:panel) } label: {
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    symbol.accessibilityHidden(true)
                    Spacer()
                    Image(systemName:"chevron.right").font(.system(size:13,weight:.semibold))
                        .foregroundColor(ghost ? .white.opacity(0.54):.secondary.opacity(0.7)).accessibilityHidden(true)
                }
                Text(panel.title).tokFont(17,weight:670).padding(.top,13)
                    .foregroundColor(ghost ? .white:.primary).minimumScaleFactor(0.85)
                Text(detail).tokFont(13).foregroundColor(ghost ? .white.opacity(0.76):.secondary)
                    .minimumScaleFactor(0.8).padding(.top,4)
            }
            .lineLimit(typeSize.isAccessibilityCategory ? nil:1)
            .multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,15).padding(.vertical,14)
            .background {
                if ghost {
                    LinearGradient(colors:[Color(red:0.105,green:0.12,blue:0.15),Color(red:0.05,green:0.062,blue:0.08)],
                                   startPoint:.leading,endPoint:.trailing)
                    RadialGradient(colors:[TokPalette.ice.opacity(model.config[.ghost] ? 0.26:0.13),Color.clear],
                                   center:.topLeading,startRadius:4,endRadius:156)
                } else {
                    TokPalette.surface(scheme)
                    RadialGradient(colors:[TokPalette.coral.opacity(0.092),Color.clear],
                                   center:.topLeading,startRadius:4,endRadius:147)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .accessibilityElement(children:.combine)
        }.buttonStyle(RowPress()).accessibilityIdentifier("JerkTok.panel."+panel.rawValue)
    }
}
