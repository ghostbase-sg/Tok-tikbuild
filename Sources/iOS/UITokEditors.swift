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
            SettingLine(.glass,hint:glassMessage)
            Divider()
            Switches([.centered,.noTitles,.tabIndicator,.tabHaptics])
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
    var body: some View {
        Card(tr("Верхняя панель","Feed header")) {
            Switches([.hideTako,.hideSearch,.hideLive])
            Divider()
            NavigationLink {
                TabEditor(header:true,source:TokTab.unique(TabLayout.topNames+TokTab.header))
            } label: {
                SettingValue {
                    Text(tr("Видимость вкладок","Tab visibility")).fixedSize(horizontal:false,vertical:true)
                } value: {
                    HStack(spacing:8) {
                        let count = model.config[.topTabs].count
                        if count > 0 {
                            Text(tr("Скрыто \(count)","\(count) hidden")).font(.footnote).foregroundColor(TokPalette.detail)
                        }
                        NextArrow()
                    }
                }.multilineTextAlignment(.leading).padding(.vertical,7).frame(minHeight:53)
                    .foregroundColor(.primary).contentShape(Rectangle())
            }.buttonStyle(RowPress()).indexed(Group.topTabs.rawValue)
        }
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
                            Text(tr("Чтобы применить изменения, включите «\(Flag.dock.title)» на предыдущем экране.",
                                    "To apply your changes, turn on “\(Flag.dock.title)” on the previous screen."))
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
            .navigationTitle(header ? tr("Верхние вкладки","Feed tabs"):tr("Нижние вкладки","Bottom tabs"))
            .navigationBarTitleDisplayMode(.inline)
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
