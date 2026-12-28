import SwiftUI

private enum VisualTheme: CaseIterable {
    case classic, frost, dusk
    var title: String {
        switch self {
        case .classic: return tr("Классика","Classic")
        case .frost: return tr("Лёд","Frost")
        case .dusk: return tr("Сумерки","Dusk")
        }
    }
    var colors:[Color] {
        switch self {
        case .classic: return [TokPalette.ice,TokPalette.coral]
        case .frost: return [Color(red:0.62,green:0.94,blue:0.97),Color(red:0.25,green:0.48,blue:0.89)]
        case .dusk: return [Color(red:1,green:0.64,blue:0.35),Color(red:0.51,green:0.16,blue:0.72)]
        }
    }
    var avatar:AvatarStyle {
        switch self {
        case .classic: return .system
        case .frost: return .soft
        case .dusk: return .cookie
        }
    }
    func applying(to current:Settings) -> Settings {
        var config = current
        config.accent = self == .classic ? .rose:(self == .frost ? .mint:.violet)
        config.customColor = nil
        config[.oled] = self == .dusk
        config.mine = avatar
        config.others = avatar
        config[.dock] = self != .classic
        config[.glass] = self == .frost
        config[.tabIndicator] = self != .classic
        return config
    }
}

struct ThemeControls: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.colorScheme) var scheme
    @State private var edit = false
    var body: some View {
        let c = model.config
        Card(tr("Темы","Themes")) {
            SettingChoices(spacing:9) {
                ForEach(VisualTheme.allCases,id:\.self) { theme in
                    themeButton(theme,active:theme.applying(to:c) == c)
                }
            }.padding(.top,13).padding(.bottom,9).indexed("theme")
            Note(tr("Тема меняет акцент, фон OLED, формы аватаров и стиль нижней панели.",
                    "Themes set the accent, OLED background, avatar shapes and tab bar style."))
                .padding(.bottom,14)
            Divider()
            VStack(alignment:.leading,spacing:9) {
                SettingValue {
                    Text(tr("Цвет акцента","Accent color"))
                } value: {
                    if let hex = c.customColor {
                        Text(String(format:"#%06X",hex)).font(.footnote.monospaced()).foregroundColor(.secondary)
                    } else { Text(c.accent.title).font(.footnote).foregroundColor(.secondary) }
                }
                SettingChoices(columns:3,spacing:0) {
                    ForEach(Tint.allCases,id:\.self) { tint in
                        let selected = tint == c.accent && c.customColor == nil
                        Button {
                            var v = c
                            v.accent = tint
                            v.customColor = nil
                            model.config = v
                        } label: {
                            Swatch(color:tint.color,chosen:selected,contrast:c.contrastOnTint)
                        }.buttonStyle(RowPress()).accessibilityLabel(tint.title).accessibilityAddTraits(selected ? .isSelected:[])
                    }
                    Button { edit = true } label: {
                        if c.customColor != nil {
                            Swatch(color:c.tint,chosen:true,contrast:c.contrastOnTint)
                        } else {
                            Circle().fill(AngularGradient(colors:[.pink,.orange,.yellow,.mint,.cyan,.blue,.purple,.pink],center:.center))
                                .frame(width:31,height:31)
                                .overlay(Circle().fill(TokPalette.surface(scheme)).frame(width:24,height:24))
                                .overlay(Image(systemName:"plus").font(.system(size:12,weight:.bold)).foregroundColor(.primary))
                                .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                        }
                    }.buttonStyle(RowPress()).accessibilityLabel(tr("Выбрать свой цвет","Pick a custom color"))
                        .accessibilityAddTraits(c.customColor != nil ? .isSelected:[])
                }.padding(.horizontal,-4)
                Note(tr("Цвет переключателей JerkTok, индикатора вкладки и шкалы времени.",
                        "Applies to JerkTok switches, the active tab indicator and the seek bar."))
            }.padding(.vertical,13).indexed("accent")
            Divider()
            SettingLine(.oled,symbol:"moon",hint:tr("Чёрный фон в тёмной теме JerkTok, в профиле и ленте.",
                                                     "Use black backgrounds in dark mode in JerkTok, profiles and the feed."))
        }
        .sheet(isPresented:$edit) { AccentPicker(initial:c.tint) }
    }
    private func themeButton(_ theme:VisualTheme,active:Bool) -> some View {
        Button {
            withAnimation(reduced ? nil:.easeInOut(duration:0.24)) { model.config = theme.applying(to:model.config) }
        } label: {
            VStack(spacing:8) {
                ZStack {
                    let colors = theme.colors
                    let surface = theme == .classic ? TokPalette.ink:(theme == .frost ? Color(red:0.29,green:0.50,blue:0.68):Color.black)
                    surface
                    LinearGradient(colors:[colors[1].opacity(0.55),.clear],startPoint:.bottomTrailing,endPoint:.center)
                    AvatarShape(kind:theme.avatar,radius:0.3)
                        .fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing))
                        .frame(width:34,height:34).offset(y:-6)
                    HStack(spacing:6) {
                        ForEach(0..<3) { i in
                            Circle().fill(i == 1 ? colors[0]:.white.opacity(0.85)).frame(width:4,height:4)
                        }
                    }.padding(.horizontal,7).padding(.vertical,3)
                        .background(.white.opacity(theme == .frost ? 0.25:0),in:Capsule()).offset(y:22)
                }
                .frame(maxWidth:.infinity,minHeight:70,maxHeight:70)
                .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                .overlay(alignment:.topTrailing) {
                    if active {
                        Image(systemName:"checkmark.circle.fill").font(.system(size:15,weight:.medium))
                            .symbolRenderingMode(.palette).foregroundStyle(.black,.white).padding(5)
                    }
                }
                Text(theme.title).font(.footnote.weight(active ? .semibold:.medium))
                    .foregroundColor(active ? .primary:.secondary).lineLimit(1).minimumScaleFactor(0.73)
            }.frame(maxWidth:.infinity)
        }.buttonStyle(RowPress()).accessibilityAddTraits(active ? .isSelected:[])
    }
}

private struct Swatch: View {
    let color:Color
    let chosen:Bool
    let contrast:Color
    var body: some View {
        Circle().fill(color).frame(width:31,height:31)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12),lineWidth:0.5))
            .overlay {
                if chosen {
                    Circle().strokeBorder(Color.primary,lineWidth:1.75).padding(-4)
                    Image(systemName:"checkmark").font(.system(size:13,weight:.bold)).foregroundColor(contrast)
                }
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
    }
}

/// Keep changes inside the sheet while dragging the system color picker.
private struct AccentPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var value:String
    init(initial:Color) { _value = State(initialValue:Self.hex(initial)) }
    private static func hex(_ color:Color) -> String {
        var r:CGFloat = 0, g:CGFloat = 0, b:CGFloat = 0, a:CGFloat = 1
        guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a) else { return "FE2C55" }
        func byte(_ value:CGFloat) -> Int { Int((min(1,max(0,value))*255).rounded()) }
        return String(format:"%02X%02X%02X",byte(r),byte(g),byte(b))
    }
    private var chosen:Int? { value.count == 6 ? Int(value,radix:16):nil }
    private var preview:Settings {
        var config = Model.shared.config
        if let chosen { config.customColor = chosen }
        return config
    }
    var body: some View {
        NavigationView {
            SettingsPage {
                Card {
                    ColorPicker(tr("Выбрать цвет","Pick a color"),selection:Binding(
                        get:{ preview.tint },set:{ value = Self.hex($0) }),supportsOpacity:false).frame(minHeight:56)
                    Divider()
                    SettingValue {
                        Text("HEX")
                    } value: {
                        HStack(spacing:7) {
                            Text("#").foregroundColor(.secondary)
                            TextField("FE2C55",text:Binding(get:{ value },set:{ input in
                                value = String(input.uppercased().filter(\.isHexDigit).prefix(6))
                            })).font(.body.monospaced()).frame(width:size.isAccessibilitySize ? nil:100)
                                .textInputAutocapitalization(.characters)
                                .disableAutocorrection(true).accessibilityLabel(tr("Код цвета","Color code"))
                        }
                    }.frame(minHeight:52)
                }
                Card(tr("Предпросмотр","Preview")) {
                    Toggle(tr("Индикатор вкладки","Active tab indicator"),isOn:.constant(true))
                        .tint(preview.readableTint).frame(minHeight:56).allowsHitTesting(false)
                    Text(tr("Пример кнопки","Example button"))
                        .font(.body.weight(.semibold)).foregroundColor(preview.contrastOnTint)
                        .frame(maxWidth:.infinity,minHeight:48).background(preview.tint,in:RoundedRectangle(cornerRadius:11))
                        .padding(.bottom,15)
                }.accessibilityHidden(true)
                if chosen == nil {
                    Note(tr("Введите шесть символов от 0 до 9 и от A до F.","Enter six characters from 0–9 and A–F."))
                }
            }
            .navigationTitle(tr("Свой цвет","Custom color")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(tr("Отмена","Cancel")) { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(tr("Готово","Done")) {
                        if let chosen { Model.shared.config.customColor = chosen; dismiss() }
                    }.disabled(chosen == nil)
                }
            }
        }.navigationViewStyle(.stack).tint(.blue)
    }
}
