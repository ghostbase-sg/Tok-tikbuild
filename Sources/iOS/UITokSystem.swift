import SwiftUI

enum TokPalette {
    static let coral = Color(red:0.995,green:0.165,blue:0.326)
    static let ice = Color(red:0.17,green:0.88,blue:0.84)
    static let ink = Color(red:0.08,green:0.08,blue:0.105)
    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white:0.118):.white
    }
    static func background(_ scheme: ColorScheme,oled: Bool) -> Color {
        if scheme == .dark { return oled ? .black:Color(white:0.063) }
        return Color(red:0.960,green:0.960,blue:0.967)
    }
}

extension Settings {
    /// Keep a user-picked color on large surfaces. For text and control outlines
    /// adjust luminance only where the color would blend into the current theme.
    var readableTint:Color {
        let seed = UIColor(tint)
        func linear(_ v:Double) -> Double { v <= 0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4) }
        func luminance(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat) -> Double {
            0.2126*linear(Double(r))+0.7152*linear(Double(g))+0.0722*linear(Double(b))
        }
        return Color(uiColor:UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            let source = seed.resolvedColor(with:traits)
            var r:CGFloat = 0, g:CGFloat = 0, b:CGFloat = 0, a:CGFloat = 1
            guard source.getRed(&r,green:&g,blue:&b,alpha:&a) else { return .label }
            let background = linear(dark ? 0.118:0.96)
            let required = traits.accessibilityContrast == .high ? 7.0:4.5
            for step in 0...13 {
                let l = luminance(r,g,b)
                let ratio = dark ? (l+0.05)/(background+0.05):(background+0.05)/(l+0.05)
                if ratio >= required || step == 13 { break }
                let end:CGFloat = dark ? 1:0
                r += (end-r)*0.12
                g += (end-g)*0.12
                b += (end-b)*0.12
            }
            return UIColor(red:r,green:g,blue:b,alpha:1)
        })
    }
}

struct CanvasColor: View {
    @ObservedObject var model = Model.shared
    @Environment(\.colorScheme) var scheme
    var body: some View { TokPalette.background(scheme,oled:model.config[.oled]).ignoresSafeArea() }
}

private struct SettingsTargetKey: EnvironmentKey {
    static let defaultValue: String? = nil
}
extension EnvironmentValues {
    var settingsTarget: String? {
        get { self[SettingsTargetKey.self] }
        set { self[SettingsTargetKey.self] = newValue }
    }
}

struct SettingsPage<Content:View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.settingsTarget) private var target
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(showsIndicators:false) {
                VStack(alignment:.leading,spacing:18,content:content)
                    .padding(.horizontal,16).padding(.top,13).padding(.bottom,36)
                    .frame(maxWidth:730).frame(maxWidth:.infinity)
            }
            .background(CanvasColor())
            .onAppear {
                guard let target else { return }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.24) {
                    withAnimation(reduced ? nil:.easeInOut(duration:0.24)) { reader.scrollTo(target,anchor:.center) }
                }
            }
        }
    }
}

private struct IndexedRow: ViewModifier {
    let key: String
    @Environment(\.settingsTarget) var target
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var marked = false
    func body(content: Content) -> some View {
        content
            .background {
                if marked {
                    RoundedRectangle(cornerRadius:10,style:.continuous).fill(Model.shared.config.readableTint.opacity(0.13))
                        .padding(.horizontal,-8).allowsHitTesting(false)
                }
            }
            .onAppear {
                guard target == key else { return }
                marked = true
                DispatchQueue.main.asyncAfter(deadline:.now()+2.1) {
                    withAnimation(reduced ? nil:.easeOut(duration:0.35)) { marked = false }
                }
            }
            .id(key)
    }
}

extension View {
    func indexed(_ key: String) -> some View { modifier(IndexedRow(key:key)) }
}

struct SectionHeading: View {
    let title: String
    init(_ title:String) { self.title = title }
    var body: some View {
        Text(title).font(Font(TypeScale.text(14,weight:580))).foregroundColor(.secondary)
            .fixedSize(horizontal:false,vertical:true)
            .padding(.horizontal,3).accessibilityAddTraits(.isHeader)
    }
}

struct Card<Content: View>: View {
    let title: String?
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) var scheme
    init(_ title: String? = nil,@ViewBuilder content:@escaping () -> Content) {
        self.title = title
        self.content = content
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if let title { SectionHeading(title) }
            VStack(alignment:.leading,spacing:0,content:content)
                .font(Font(TypeScale.text(16,weight:465))).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,16).padding(.vertical,2)
                .background(TokPalette.surface(scheme),in:RoundedRectangle(cornerRadius:15,style:.continuous))
        }
    }
}
struct Note: View {
    let text: String
    init(_ text:String) { self.text = text }
    var body: some View {
        Text(text).font(Font(TypeScale.text(13))).foregroundColor(.secondary)
            .fixedSize(horizontal:false,vertical:true).lineSpacing(1.3).padding(.horizontal,3)
    }
}

struct SettingLine: View {
    @ObservedObject var model = Model.shared
    let flag: Flag
    let symbol: String?
    let hint: String?
    var title: String?
    init(_ flag: Flag,symbol:String? = nil,hint:String? = nil,title: String? = nil) {
        self.flag = flag; self.symbol = symbol; self.hint = hint; self.title = title
    }
    var body: some View {
        let pinned = model.config.pinned?.contains(flag) == true
        Toggle(isOn:model.toggle(flag)) {
            HStack(alignment:hint == nil ? .center:.top,spacing:12) {
                if let symbol {
                    Image(systemName:symbol).font(.system(size:18,weight:.medium))
                        .frame(width:22,height:21).accessibilityHidden(true)
                }
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:5) {
                        Text(title ?? flag.title).fixedSize(horizontal:false,vertical:true)
                        if pinned && title == nil {
                            Image(systemName:"pin.fill").font(.caption2).foregroundColor(.secondary)
                                .accessibilityLabel(tr("Закреплено","Pinned"))
                        }
                    }
                    if let hint {
                        Text(hint).font(Font(TypeScale.text(13))).foregroundColor(.secondary)
                            .fixedSize(horizontal:false,vertical:true).lineSpacing(1)
                    }
                }
            }.padding(.vertical,hint == nil ? 10:13)
        }
        .frame(minHeight:53).tint(model.config.customColor == nil ? model.config.tint:model.config.readableTint)
        .accessibilityIdentifier("JerkTok.setting."+flag.rawValue)
        .contextMenu {
            if flag.canPin {
                let full = !pinned && (model.config.pinned?.count ?? 0) >= 5
                Button { model.setPinned(flag,!pinned) } label: {
                    if pinned { Label(tr("Открепить","Unpin"),systemImage:"pin.slash") }
                    else if full { Label(tr("Уже закреплено 5","Already pinned 5"),systemImage:"pin.slash") }
                    else { Label(tr("Закрепить в JerkTok","Pin to JerkTok"),systemImage:"pin") }
                }.disabled(full)
            }
        }
        .indexed(flag.rawValue)
    }
}

struct Switches: View {
    let flags:[Flag]
    init(_ options:[Flag]) { flags = options }
    var body: some View {
        ForEach(flags,id:\.self) { flag in
            if flag != flags.first { Divider() }
            SettingLine(flag)
        }
    }
}

struct NextArrow: View {
    var body: some View {
        Image(systemName:"chevron.right").font(.system(size:13,weight:.semibold))
            .foregroundColor(Color.secondary.opacity(0.62)).accessibilityHidden(true)
    }
}
struct RowPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduced
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.53:1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.987:1)
            .animation(reduced ? nil:.easeOut(duration:0.12),value:configuration.isPressed)
    }
}

/// A slider previews values locally. The host refresh happens on commit, not
/// for every point of the drag. VoiceOver updates commit individually.
struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: (Double) -> String
    var preview: ((Double?) -> Void)? = nil
    @State private var draft: Double?
    @State private var tracking = false
    private var sliding: Binding<Double> {
        Binding(get:{ draft ?? value },set:{ v in
            if tracking { draft = v; preview?(v) }
            else { value = v }
        })
    }
    private func commit() {
        tracking = false
        if let draft { value = draft; self.draft = nil }
        preview?(nil)
    }
    var body: some View {
        VStack(spacing:6) {
            HStack {
                Text(title)
                Spacer(minLength:6)
                Text(label(draft ?? value)).font(.subheadline.weight(.medium)).monospacedDigit().foregroundColor(.secondary)
            }
            Slider(value:sliding,in:range,step:step,onEditingChanged:{ moving in
                if moving { tracking = true } else { commit() }
            }).accessibilityLabel(title).accessibilityValue(label(draft ?? value))
        }.padding(.top,13).padding(.bottom,9).onDisappear { if tracking { commit() } }
    }
}

struct SearchLine: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        HStack(spacing:11) {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").font(.system(size:16,weight:.medium)).foregroundColor(.secondary)
                TextField(placeholder,text:$text).focused($focus)
                    .submitLabel(.search).textInputAutocapitalization(.never).disableAutocorrection(true)
                    .font(Font(TypeScale.text(16)))
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName:"xmark.circle.fill").foregroundColor(.secondary)
                            .frame(width:32,height:42).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(tr("Очистить","Clear"))
                }
            }.padding(.leading,13).padding(.trailing,6).frame(minHeight:43)
                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:11,style:.continuous))
                .contentShape(Rectangle()).onTapGesture { focus = true }
            if focus {
                Button(tr("Отмена","Cancel")) { text = ""; focus = false }
                    .foregroundColor(.primary).font(.subheadline.weight(.medium)).frame(minHeight:44)
                    .transition(.move(edge:.trailing).combined(with:.opacity))
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.18),value:focus)
    }
}
