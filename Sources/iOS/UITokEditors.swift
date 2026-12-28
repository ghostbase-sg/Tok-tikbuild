import SwiftUI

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
            SettingLine(.dock,symbol:"rectangle.bottomthird.inset.filled")
            if c[.dock] {
                DockPreview(names:tabs,config:preview).padding(.bottom,5)
                NavigationLink { TabEditor(header:false,source:tabs) } label: {
                    SettingValue {
                        HStack(spacing:9) {
                            Image(systemName:"arrow.up.arrow.down").font(.system(size:17,weight:.medium)).frame(width:22)
                            Text(tr("Порядок и видимость","Order and visibility"))
                        }
                    } value: {
                        HStack(spacing:9) {
                            let hidden = Set(c[.hiddenTabs].map(TokTab.key))
                            let visible = tabs.filter { !hidden.contains(TokTab.key($0)) }
                            Text("\(visible.isEmpty ? tabs.count:visible.count) / \(tabs.count)")
                                .font(.subheadline.monospacedDigit()).foregroundColor(TokPalette.detail)
                            NextArrow()
                        }
                    }.multilineTextAlignment(.leading).foregroundColor(.primary)
                        .padding(.vertical,7).frame(minHeight:54).contentShape(Rectangle())
                }.buttonStyle(RowPress())
                    .indexed(target == Group.hiddenTabs.rawValue ? Group.hiddenTabs.rawValue:Group.tabOrder.rawValue)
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
                ValueSlider(title:tr("Расстояние между вкладками","Tab spacing"),value:model.preference(\.barSpacing,1),
                            range:0.6...1,step:0.05,label:percent,preview:{ spacing = $0 }).indexed("tabSpacing")
                Divider()
                Button(tr("Сбросить размеры","Reset sizes")) {
                    var config = model.config
                    config.barScale = nil
                    config.barSpacing = nil
                    model.config = config
                }.frame(minHeight:48).disabled(c.barScale ?? 1 == 1 && c.barSpacing ?? 1 == 1)
            }
        }
        .onAppear { if c[.dock] { discover() } }
        .onChange(of:c[.dock]) { enabled in if enabled { discover() } }
        .animation(reduced ? nil:.easeInOut(duration:0.22),value:c[.dock])
    }
    private var glassMessage:String {
        if #available(iOS 26,*) {
            return tr("Использовать системное стекло под вкладками.","Use system glass behind the tabs.")
        }
        return tr("На этой версии iOS доступно системное размытие.","This iOS version uses the system blur effect.")
    }
    private func discover() {
        if TabLayout.names.isEmpty { _ = TabLayout.discover() }
        names = TabLayout.names
    }
    private func percent(_ value:Double) -> String { "\(Int((value*100).rounded()))%" }
}

private struct TabIconPicker: View {
    @ObservedObject var model = Model.shared
    @Environment(\.dynamicTypeSize) var size
    var body: some View {
        let config = model.config
        let selected = config.tabIcons ?? .original
        VStack(alignment:.leading,spacing:9) {
            Text(tr("Значки нижних вкладок","Tab bar icons"))
            let columns = Array(repeating:GridItem(.flexible(),spacing:6),count:size.isAccessibilitySize ? 1:3)
            LazyVGrid(columns:columns,spacing:6) {
                ForEach(TabIcons.allCases,id:\.self) { style in
                    let active = style == selected
                    Button { model.config.tabIcons = style == .original ? nil:style } label: {
                        VStack(spacing:7) {
                            HStack(spacing:7) {
                                Image(systemName:style.symbol("home") ?? "house.fill")
                                Image(systemName:style.symbol("inbox") ?? "bubble.left")
                            }.font(.system(size:15,weight:.medium))
                            Text(style.title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.73)
                        }
                        .frame(maxWidth:.infinity,minHeight:65)
                        .foregroundColor(.primary)
                        .background(active ? config.readableTint.opacity(0.12):Color.secondary.opacity(0.06),
                                    in:RoundedRectangle(cornerRadius:11,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:11,style:.continuous)
                            .strokeBorder(active ? config.readableTint:.clear,lineWidth:1.5))
                    }.buttonStyle(RowPress()).accessibilityLabel(style.title)
                        .accessibilityAddTraits(active ? .isSelected:[])
                        .accessibilityIdentifier("JerkTok.tabIcons."+style.rawValue)
                }
            }
            if selected != .original {
                Note(tr("Меняются только статичные значки. Кнопка создания и анимации останутся прежними.",
                        "Only static icons change. TikTok keeps the Create button and its animations."))
            }
        }.padding(.vertical,13)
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
            SettingLine(.hideTako,symbol:"sparkles")
            Divider().padding(.leading,34)
            SettingLine(.hideSearch,symbol:"magnifyingglass")
            Divider().padding(.leading,34)
            SettingLine(.hideLive,symbol:"dot.radiowaves.left.and.right")
            Divider().padding(.leading,34)
            NavigationLink {
                TabEditor(header:true,source:TokTab.unique(TabLayout.topNames+TokTab.header))
            } label: {
                SettingValue {
                    HStack(spacing:12) {
                        Image(systemName:"rectangle.topthird.inset.filled").font(.system(size:17)).frame(width:22)
                        Text(tr("Видимость вкладок","Tab visibility"))
                    }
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
    private var hidden:Set<String> { Set(model.config[kind].map(TokTab.key)) }
    private var entries:[String] {
        let all = TokTab.unique(source+model.config[kind])
        if header { return all }
        let order = model.config[.tabOrder].map(TokTab.key)
        return all.enumerated().sorted { a,b in
            let i = order.firstIndex(of:TokTab.key(a.element)) ?? .max
            let j = order.firstIndex(of:TokTab.key(b.element)) ?? .max
            return i == j ? a.offset < b.offset:i < j
        }.map(\.element)
    }
    private var canAdd:Bool {
        let key = TokTab.key(custom)
        return !key.isEmpty && key.count <= 100 && !hidden.contains(key) && model.config[kind].count < 500
    }
    var body: some View {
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
                    Text(tr("Если нужной вкладки нет в списке, введите её название как в ленте.",
                            "If a tab is missing here, enter its name exactly as it appears in the feed."))
                }
            } else {
                Section {
                    DockPreview(names:source,config:model.config).listRowInsets(EdgeInsets())
                } footer: {
                    Text(tr("Перетаскивайте за полоски справа. Глаз скрывает и возвращает вкладку.",
                            "Drag the handles to reorder. Tap an eye to hide or show a tab."))
                }
            }
            Section {
                ForEach(entries,id:\.self) { raw in
                    row(raw)
                }.onMove(perform:header ? nil:move)
            } footer: {
                Text(header
                     ? tr("Вкладки зависят от аккаунта и региона. Скрытие меняет только верхнюю панель.",
                          "Tabs vary by account and region. Hiding them affects only the feed header.")
                     : tr("Оставьте хотя бы одну вкладку. Отключение нижней панели сохранит выбранный порядок.",
                          "Keep at least one tab visible. Turning customization off preserves your order."))
            }
            Section {
                Button(tr("Восстановить исходный вид","Restore default layout")) {
                    var config = model.config
                    config[kind] = []
                    if !header { config[.tabOrder] = [] }
                    model.config = config
                }.frame(minHeight:44).buttonStyle(.borderless)
            }
        }.listStyle(.insetGrouped)
            .environment(\.editMode,.constant(header ? .inactive:.active))
            .navigationTitle(header ? tr("Верхние вкладки","Feed tabs"):tr("Нижние вкладки","Bottom tabs"))
            .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ raw:String) -> some View {
        let key = TokTab.key(raw)
        let off = hidden.contains(key)
        let sourceKeys = source.map(TokTab.key)
        let last = sourceKeys.contains(key) && !off && sourceKeys.filter { !hidden.contains($0) }.count <= 1
        return HStack(spacing:11) {
            Image(systemName:TokTab.symbol(raw)).font(.system(size:18,weight:.medium)).frame(width:23)
            Text(TokTab.title(raw)).font(Font(TypeScale.text(16,weight:485)))
            Spacer(minLength:4)
            Button {
                withAnimation(reduced ? nil:.easeInOut(duration:0.18)) {
                    var list = model.config[kind]
                    if off { list.removeAll { TokTab.key($0) == key } }
                    else { list.append(raw) }
                    model.config[kind] = list
                }
            } label: {
                Image(systemName:off ? "eye.slash":"eye.fill")
                    .foregroundColor(off || last ? .secondary:.primary)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.borderless).disabled(last)
                .accessibilityLabel(TokTab.title(raw))
                .accessibilityValue(off ? tr("Скрыто","Hidden"):tr("Видно","Visible"))
                .accessibilityHint(last ? tr("Последнюю вкладку скрыть нельзя","One tab must remain visible"):
                                        (off ? tr("Показать","Show"):tr("Скрыть","Hide")))
        }.foregroundColor(off ? .secondary:.primary)
    }
    private func move(_ source:IndexSet,_ destination:Int) {
        var values = entries
        values.move(fromOffsets:source,toOffset:destination)
        model.config[.tabOrder] = values
    }
    private func add() {
        guard canAdd else { return }
        model.config[kind].append(custom.trimmingCharacters(in:.whitespacesAndNewlines))
        custom = ""
        typing = false
    }
}
