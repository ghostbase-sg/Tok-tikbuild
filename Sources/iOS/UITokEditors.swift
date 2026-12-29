import SwiftUI

private func profileAccessHint(_ applied:Bool) -> String {
    let status = applied ? tr("Вкладка «Профиль» скрыта.","The Profile tab is hidden."):
        tr("После применения вкладка «Профиль» скроется.","Applying these changes will hide the Profile tab.")
    return status + " " + tr("Чтобы открыть настройки JerkTok, коснитесь нижней панели двумя пальцами.",
                              "Tap the tab bar with two fingers to open JerkTok settings.")
}

struct DockControls: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.settingsTarget) var target
    @State private var names:[String] = []
    @State private var scale:Double?
    @State private var spacing:Double?
    private var preview:Settings {
        var config = model.config
        config.barScale = scale ?? config.barScale
        config.barSpacing = spacing ?? config.barSpacing
        return config
    }
    private var tabs:[String] { TokTab.unique(names.isEmpty ? TokTab.home:names) }
    var body: some View {
        let c = model.config
        Card(tr("Нижняя панель","Tab bar")) {
            SettingLine(.dock,hint:c[.dock] ? nil:
                        tr("Изменения видны в примере. Включите, чтобы применить их в TikTok.",
                           "Changes appear in the preview. Turn this on to apply them in TikTok."))
            let hidden = TokTab.hidden(c[.hiddenTabs],among:tabs)
            DockPreview(names:tabs,config:preview).padding(.bottom,5)
            NavigationLink { TabEditor(header:false,source:tabs) } label: {
                SettingValue {
                    Text(tr("Порядок и видимость","Order and visibility")).fixedSize(horizontal:false,vertical:true)
                } value: {
                    HStack(spacing:9) {
                        let visible = tabs.filter { !hidden.contains(TokTab.key($0)) }
                        let count = visible.isEmpty ? tabs.count:visible.count
                        Text("\(count) / \(tabs.count)")
                            .font(.subheadline.monospacedDigit()).foregroundColor(TokPalette.detail)
                            .accessibilityLabel(tr("Видно \(count) из \(tabs.count)","\(count) of \(tabs.count) visible"))
                        NextArrow()
                    }
                }.multilineTextAlignment(.leading).foregroundColor(.primary)
                    .padding(.vertical,7).frame(minHeight:54).contentShape(Rectangle())
            }.buttonStyle(RowPress())
                .indexed(target == Group.hiddenTabs.rawValue ? Group.hiddenTabs.rawValue:Group.tabOrder.rawValue)
            if hidden.contains("profile") {
                Note(profileAccessHint(c[.dock])).padding(.bottom,13)
            }
            Divider()
            TabIconPicker().indexed("tabIcons")
            Divider()
            if TabLayout.nativeGlass {
                Note(tr("TikTok уже использует Liquid Glass. Активную вкладку выделяет стеклянная капсула.",
                        "TikTok already uses Liquid Glass to highlight the selected tab."))
                    .padding(.vertical,12).indexed(Flag.glass.rawValue)
            } else {
                SettingLine(.glass,hint:glassMessage)
            }
            Divider()
            SettingLine(.centered,hint:tr("Собрать видимые вкладки ближе к центру экрана.",
                                          "Bring the visible tabs closer to the center of the screen."))
            Divider()
            SettingLine(.noTitles)
            Divider()
            if !c[.glass] && !TabLayout.nativeGlass {
                SettingLine(.tabIndicator,hint:tr("Полоска над активной вкладкой.","A line above the selected tab."))
                Divider()
            } else if target == Flag.tabIndicator.rawValue && TabLayout.nativeGlass {
                Note(tr("В этой панели TikTok сам выделяет активную вкладку.",
                        "TikTok highlights the active tab on this bar."))
                    .padding(.vertical,10).indexed(Flag.tabIndicator.rawValue)
            } else if target == Flag.tabIndicator.rawValue {
                Note(tr("В Liquid Glass активную вкладку выделяет стеклянная капсула. Выключите Liquid Glass, чтобы настроить полоску.",
                        "Liquid Glass highlights the active tab with a glass shape. Turn it off to customize the line."))
                    .padding(.vertical,10).indexed(Flag.tabIndicator.rawValue)
                Divider()
            }
            SettingLine(.tabHaptics)
            Divider()
            ValueSlider(title:tr("Размер значков","Icon size"),value:model.preference(\.barScale,1),
                        range:0.75...1.3,step:0.05,label:percent,preview:{ scale = $0 }).indexed("tabScale")
            Divider()
            ValueSlider(title:tr("Интервал между вкладками","Tab spacing"),value:model.preference(\.barSpacing,1),
                        range:0.6...1,step:0.05,label:percent,preview:{ spacing = $0 }).indexed("tabSpacing")
            if (c.barScale ?? 1) != 1 || (c.barSpacing ?? 1) != 1 {
                Divider()
                Button(tr("Сбросить размеры","Reset sizes")) {
                    var config = model.config
                    config.barScale = nil
                    config.barSpacing = nil
                    model.config = config
                }.frame(minHeight:48)
            }
        }
        .onAppear { discover() }
        .onChange(of:c[.dock]) { enabled in if enabled { discover() } }
        .animation(reduced ? nil:.easeInOut(duration:0.22),value:c[.dock])
    }
    private var glassMessage:String? {
        if #available(iOS 26,*) { return nil }
        return tr("На этой версии iOS используется размытие.","This version of iOS uses blur.")
    }
    private func discover() {
        _ = TabLayout.discover()
        names = TabLayout.names
    }
    private func percent(_ value:Double) -> String { "\(Int((value*100).rounded()))%" }
}

private struct TabIconPicker: View {
    @ObservedObject var model = Model.shared
    private var style:Binding<TabIcons> {
        Binding(get:{ model.config.tabIcons ?? .original },
                set:{ model.config.tabIcons = $0 == .original ? nil:$0 })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            ChoiceRow(title:tr("Значки вкладок","Tab icons"),values:TabIcons.allCases,
                      selection:style,label:{ $0.title })
                .accessibilityIdentifier("JerkTok.tabIcons")
            if style.wrappedValue != .original {
                Note(tr("Кнопка «+» и анимации не меняются.",
                        "The Create button and animations stay unchanged.")).padding(.bottom,12)
            }
        }
    }
}

private struct DockPreview: View {
    let names:[String]
    let config:Settings
    @State private var selected = 0
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        let items = names.indices.map { DockItem(id:$0,name:names[$0],image:nil) }
        let visible = ordered(items,config)
        let active = visible.contains(where:{ $0.id == selected }) ? selected:visible.first?.id ?? 0
        ZStack(alignment:.bottom) {
            TwilightPreview()
            LinearGradient(colors:[.clear,.black.opacity(0.65)],startPoint:.top,endPoint:.bottom)
            DockView(items:visible,selected:active,config:config) { i in
                if selected != i && config[.tabHaptics] { UISelectionFeedbackGenerator().selectionChanged() }
                withAnimation(reduced ? nil:.spring(response:0.32,dampingFraction:0.86)) { selected = i }
            }
        }.frame(height:111).clipShape(RoundedRectangle(cornerRadius:13,style:.continuous))
            .animation(reduced ? nil:.easeInOut(duration:0.24),value:config.enabled)
            .accessibilityElement(children:.contain).accessibilityLabel(tr("Предпросмотр вкладок","Tab bar preview"))
    }
}

struct HeaderControls: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var found:[String] = []
    private var tabs:[String] {
        let known = found.isEmpty ? ["following","shop","for you"]:found
        return TokTab.unique(known).filter { !["search","live"].contains(TokTab.key($0)) }
    }

    var body: some View {
        let c = model.config
        let hidden = TokTab.hidden(c[.topTabs],among:tabs)
        let visible = tabs.filter { !hidden.contains(TokTab.key($0)) }
        Card(tr("Вкладки в ленте","Feed tabs")) {
            HeaderPreview(names:visible,hideSearch:c[.hideSearch],hideLive:c[.hideLive])
                .padding(.vertical,12)
            ForEach(tabs,id:\.self) { raw in
                let off = hidden.contains(TokTab.key(raw))
                let last = !off && visible.count < 2
                Divider()
                Button {
                    var choices = c[.topTabs].filter { TokTab.key($0) != TokTab.key(raw) }
                    if !off { choices.append(raw) }
                    withAnimation(reduced ? nil:.easeInOut(duration:0.18)) { model.config[.topTabs] = choices }
                } label: {
                    HStack(spacing:10) {
                        Text(TokTab.title(raw)).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                            .foregroundColor(off ? TokPalette.detail:.primary)
                        Spacer(minLength:0)
                        Text(off ? tr("Скрыто","Hidden"):tr("Видно","Visible")).tokFont(14).foregroundColor(TokPalette.detail)
                        Image(systemName:off ? "eye.slash":"eye")
                            .font(.system(size:16,weight:.medium)).frame(width:24)
                            .foregroundColor(off || last ? TokPalette.detail:.primary)
                    }.padding(.vertical,6).frame(minHeight:50).contentShape(Rectangle())
                }.buttonStyle(RowPress()).disabled(last)
                    .accessibilityLabel(TokTab.title(raw))
                    .accessibilityValue(off ? tr("Скрыто","Hidden"):tr("Видно","Visible"))
                    .accessibilityHint(last ? tr("Оставьте одну вкладку","Keep one tab visible"):
                        (off ? tr("Показать","Show"):tr("Скрыть","Hide")))
            }
            if visible.count == 1 {
                Note(tr("Последняя вкладка остаётся по центру.","The remaining tab stays centered."))
                    .padding(.bottom,10)
            }
            Divider()
            NavigationLink {
                TabEditor(header:true,source:TokTab.unique(tabs+TokTab.header))
            } label: {
                HStack(spacing:8) {
                    Text(tr("Другие вкладки и сброс","More tabs and reset")).multilineTextAlignment(.leading)
                    Spacer(minLength:0)
                    NextArrow()
                }.frame(minHeight:52).contentShape(Rectangle()).foregroundColor(.primary)
            }.buttonStyle(RowPress())
        }.indexed(Group.topTabs.rawValue)
        Card(tr("Кнопки","Buttons")) { Switches([.hideSearch,.hideLive,.hideTako]) }
            .onAppear {
                FeedTabLayout.refresh()
                found = TabLayout.topNames
            }
    }
}

private struct HeaderPreview:View {
    let names:[String]
    let hideSearch:Bool
    let hideLive:Bool
    var body:some View {
        let sample = Array(names.suffix(3))
        let active = sample.first(where:{ TokTab.key($0) == "for you" }) ?? sample.last
        ZStack {
            HStack {
                if !hideLive { Image(systemName:"dot.radiowaves.left.and.right") }
                Spacer()
                if !hideSearch { Image(systemName:"magnifyingglass") }
            }.font(.system(size:16,weight:.semibold)).padding(.horizontal,12)
            HStack(spacing:10) {
                ForEach(sample,id:\.self) { name in
                    let selected = active == name
                    Text(TokTab.title(name)).tokFont(13,weight:selected ? 700:520)
                        .lineLimit(1).minimumScaleFactor(0.68).foregroundColor(.white.opacity(selected ? 1:0.7))
                        .overlay(alignment:.bottom) {
                            if selected { Capsule().fill(.white).frame(width:21,height:2).offset(y:6) }
                        }
                }
            }.padding(.horizontal,40)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(height:68).foregroundColor(.white)
        .background(Color(white:0.065),in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .accessibilityHidden(true)
    }
}

private struct TabEditor: View {
    @ObservedObject var model = Model.shared
    let header: Bool
    let source:[String]
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var custom = ""
    @FocusState private var typing:Bool
    private var kind:Group { header ? .topTabs:.hiddenTabs }
    private var known:[String] {
        header && !TabLayout.topNames.isEmpty ? TabLayout.topNames:source
    }
    private var global:Set<String> { header ? model.config.hiddenHeaderButtons:[] }
    private var hidden:Set<String> { TokTab.hidden(model.config[kind] + Array(global),among:known) }
    private var last:String? {
        let off = hidden
        let routes = Set(known.map(TokTab.key)).subtracting(off).subtracting(["+"])
        return routes.count == 1 ? routes.first:nil
    }
    private var requested:[String] {
        let off = hidden
        return model.config[kind].filter { off.contains(TokTab.key($0)) }
    }
    private var entries:[String] {
        let all = TokTab.unique(source+model.config[kind])
        if header { return all }
        return TokTab.positions(all,order:model.config[.tabOrder]).map { all[$0] }
    }
    private var canAdd:Bool {
        let key = TokTab.key(custom)
        return !key.isEmpty && key.count <= 100 && !hidden.contains(key) && key != last && requested.count < 500
    }
    private var mode:Binding<EditMode> { .constant(header ? .inactive:.active) }
    var body: some View {
        let off = hidden
        let finalRoute = last
        let controlled = global
        List {
            if header {
                Section {
                    SettingValue {
                        TextField(tr("Название вкладки","Tab name"),text:$custom)
                            .focused($typing).textInputAutocapitalization(.never).disableAutocorrection(true)
                            .submitLabel(.done).onSubmit(add)
                    } value: {
                        Button(action:add) {
                            Text(tr("Скрыть","Hide")).frame(minHeight:44)
                        }.buttonStyle(.borderless).disabled(!canAdd)
                    }
                } footer: {
                    Text(tr("Нет вкладки в списке? Введите название как в ленте.",
                            "Missing a tab? Enter its name as it appears in the feed."))
                }
            } else {
                Section {
                    DockPreview(names:source,config:model.config).listRowInsets(EdgeInsets())
                } footer: {
                    VStack(alignment:.leading,spacing:7) {
                        Text(tr("Тяните за полоски справа, чтобы поменять порядок. Нажмите на глаз, чтобы скрыть или вернуть вкладку.",
                                "Drag to reorder. Tap the eye to hide or show a tab."))
                        if !model.config[.dock] {
                            Button(tr("Включить изменения в TikTok","Apply changes in TikTok")) { model.config[.dock] = true }
                            .frame(minHeight:44).buttonStyle(.borderless)
                        }
                        if off.contains("profile") { Text(profileAccessHint(model.config[.dock])).foregroundColor(.primary) }
                    }
                }
            }
            Section {
                if header {
                    ForEach(entries,id:\.self) { row($0,hidden:off,lastRoute:finalRoute,controlled:controlled) }
                } else {
                    ForEach(entries,id:\.self) { row($0,hidden:off,lastRoute:finalRoute) }
                        .onMove { offsets,index in move(offsets,index) }
                }
            } footer: {
                if header {
                    if !controlled.isEmpty {
                        Text(tr("Кнопки LIVE и поиска можно вернуть в разделе «Верхняя панель».",
                                "Restore LIVE and search buttons in Feed header."))
                    } else {
                        Text(tr("Вкладки зависят от аккаунта и региона.",
                                "Tabs vary by account and region."))
                    }
                } else {
                    Text(tr("Оставьте хотя бы одну вкладку помимо кнопки «+».",
                            "Keep at least one tab besides Create."))
                }
            }
            Section {
                Button(header ? tr("Сбросить видимость вкладок","Reset tab visibility"):
                                tr("Сбросить порядок и видимость","Reset order and visibility")) {
                    var config = model.config
                    config.lists.removeValue(forKey:kind.rawValue)
                    if !header { config.lists.removeValue(forKey:Group.tabOrder.rawValue) }
                    model.config = config
                }.frame(minHeight:44).buttonStyle(.borderless)
                    .disabled(model.config[kind].isEmpty && (header || model.config[.tabOrder].isEmpty))
            }
        }.listStyle(.insetGrouped)
            .environment(\.editMode,mode)
            .settingsListSurface()
            .settingsHeader(header ? tr("Верхние вкладки","Feed tabs"):tr("Нижние вкладки","Bottom tabs"))
    }
    private func row(_ raw:String,hidden:Set<String>,lastRoute:String?,controlled:Set<String> = []) -> some View {
        let key = TokTab.key(raw)
        let off = hidden.contains(key)
        let last = key == lastRoute
        let locked = off && controlled.contains(key)
        return HStack(spacing:11) {
            Image(systemName:TokTab.symbol(raw)).font(.system(size:18,weight:.medium)).frame(width:23).accessibilityHidden(true)
            Text(TokTab.title(raw)).tokFont(16,weight:485).fixedSize(horizontal:false,vertical:true).accessibilityHidden(true)
            Spacer(minLength:4)
            Button {
                withAnimation(reduced ? nil:.easeInOut(duration:0.18)) {
                    var list = requested
                    if off { list.removeAll { TokTab.key($0) == key } }
                    else { list.append(raw) }
                    model.config[kind] = list
                }
            } label: {
                Image(systemName:locked ? "lock":(off ? "eye.slash":"eye.fill"))
                    .foregroundColor(off || last ? .secondary:.primary)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.borderless).disabled(last || locked)
                .accessibilityLabel(TokTab.title(raw))
                .accessibilityValue(off ? tr("Скрыто","Hidden"):tr("Видно","Visible"))
                .accessibilityHint(locked ? tr("Скрыто в разделе «Верхняя панель»","Hidden in Feed header"):
                                    (last ? tr("Последнюю вкладку скрыть нельзя","One tab must remain visible"):
                                        (off ? tr("Показать","Show"):tr("Скрыть","Hide"))))
        }.foregroundColor(off ? .secondary:.primary)
    }
    private func move(_ source:IndexSet,_ destination:Int) {
        var values = entries
        guard (0...values.count).contains(destination), source.allSatisfy(values.indices.contains) else { return }
        values.move(fromOffsets:source,toOffset:destination)
        model.config[.tabOrder] = TokTab.mergedOrder(values,preserving:model.config[.tabOrder])
    }
    private func add() {
        guard canAdd else { return }
        model.config[kind] = requested + [custom.trimmingCharacters(in:.whitespacesAndNewlines)]
        custom = ""
        typing = false
    }
}
