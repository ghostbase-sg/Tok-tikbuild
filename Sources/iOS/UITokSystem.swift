import SwiftUI

/// Hosting controllers and individual previews can override Dynamic Type.
/// Preserve the registered TikTok face and its axes, but use the absolute
/// point size from SwiftUI instead of scaling a UIKit-scaled font twice.
private struct SettingsFont: ViewModifier {
    let points: CGFloat
    let weight: Int
    @ScaledMetric private var scaled: CGFloat
    init(_ points:CGFloat,weight:Int) {
        self.points = points
        self.weight = weight
        let style:Font.TextStyle = points <= 13 ? .footnote:(points <= 15 ? .subheadline:.body)
        _scaled = ScaledMetric(wrappedValue:points,relativeTo:style)
    }
    func body(content:Content) -> some View {
        let face = TypeScale.text(points,weight:weight)
        let font = abs(face.pointSize-scaled) < 0.01 ? face:face.withSize(scaled)
        return content.font(Font(font))
    }
}

extension View {
    func tokFont(_ points:CGFloat,weight:Int = 400) -> some View {
        modifier(SettingsFont(points,weight:weight))
    }
}

enum TokPalette {
    static let coral = Color(red:0.995,green:0.165,blue:0.326)
    static let ice = Color(red:0.17,green:0.88,blue:0.84)
    static let ink = Color(red:0.08,green:0.08,blue:0.105)
    static let detail = Color(uiColor:UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        if traits.accessibilityContrast == .high { return UIColor(white:dark ? 0.83:0.26,alpha:1) }
        return dark ? UIColor(red:0.69,green:0.69,blue:0.72,alpha:1):
                      UIColor(red:0.39,green:0.39,blue:0.42,alpha:1)
    })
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
    var search:String? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.settingsTarget) private var target
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(showsIndicators:false) {
                VStack(alignment:.leading,spacing:16,content:content)
                    .padding(.horizontal,16).padding(.top,10).padding(.bottom,32)
                    .frame(maxWidth:730).frame(maxWidth:.infinity)
            }
            .settingsScrollEdge()
            .background(CanvasColor())
            .onChange(of:search) { value in
                // Closing a long results list must return to the search field,
                // not the same offset somewhere in the normal settings list.
                if value?.isEmpty == true { reader.scrollTo("JerkTok.search",anchor:.top) }
            }
            .task(id:target) {
                guard let target else { return }
                // Allow the pushed page and any newly enabled rows to settle.
                // Navigating away cancels the pending scroll.
                do { try await Task.sleep(nanoseconds:240_000_000) } catch { return }
                withAnimation(reduced ? nil:.easeInOut(duration:0.24)) { reader.scrollTo(target,anchor:.center) }
            }
        }
    }
}

private struct SearchHighlight: View {
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var marked = true
    var body: some View {
        RoundedRectangle(cornerRadius:10,style:.continuous).fill(Model.shared.config.readableTint)
            .opacity(marked ? 0.13:0)
            .padding(.horizontal,-8).allowsHitTesting(false).accessibilityHidden(true)
            .task {
                marked = true
                do { try await Task.sleep(nanoseconds:2_100_000_000) } catch { return }
                withAnimation(reduced ? nil:.easeOut(duration:0.35)) { marked = false }
            }
    }
}

private struct IndexedRow: ViewModifier {
    let key: String
    @Environment(\.settingsTarget) var target
    func body(content: Content) -> some View {
        content.background { if target == key { SearchHighlight() } }.id(key)
    }
}

extension View {
    func indexed(_ key: String) -> some View { modifier(IndexedRow(key:key)) }
}

struct SectionHeading: View {
    let title: String
    init(_ title:String) { self.title = title }
    var body: some View {
        Text(title).tokFont(14,weight:560).foregroundColor(TokPalette.detail)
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
                .tokFont(16,weight:450).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,16).padding(.vertical,2)
                .background(TokPalette.surface(scheme),in:RoundedRectangle(cornerRadius:10,style:.continuous))
        }
    }
}
struct Note: View {
    let text: String
    init(_ text:String) { self.text = text }
    var body: some View {
        Text(text).tokFont(13).foregroundColor(TokPalette.detail)
            .fixedSize(horizontal:false,vertical:true).lineSpacing(1.3).padding(.horizontal,3)
    }
}

/// Keep the same reading order when a larger type size moves a value onto
/// its own line. The title and value both get the full available width.
struct SettingValue<Title:View,Value:View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder var title:() -> Title
    @ViewBuilder var value:() -> Value
    var body: some View {
        if size.isAccessibilitySize {
            VStack(alignment:.leading,spacing:4) {
                title()
                value()
            }
            .multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
            .fixedSize(horizontal:false,vertical:true)
        } else {
            HStack(spacing:9) {
                title().frame(maxWidth:.infinity,alignment:.leading)
                value()
            }
        }
    }
}

struct SettingChoices<Content:View>: View {
    let columns:Int
    let spacing:CGFloat
    @ViewBuilder let content:() -> Content
    @Environment(\.dynamicTypeSize) private var size
    init(columns:Int = 1,spacing:CGFloat,@ViewBuilder content:@escaping () -> Content) {
        self.columns = columns
        self.spacing = spacing
        self.content = content
    }
    var body: some View {
        if size.isAccessibilitySize {
            let count = size >= .accessibility4 ? min(2,columns):columns
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:spacing),count:count),
                      spacing:max(8,spacing),content:content)
        } else { HStack(spacing:spacing,content:content) }
    }
}

extension Model {
    func changePin(_ flag:Flag,replacing previous:Flag? = nil) {
        guard flag.canPin else { return }
        let current = config.pinned ?? []
        if let previous {
            guard !current.contains(flag), let index = current.firstIndex(of:previous) else { return }
            var updated = current
            updated[index] = flag
            config.pinned = updated
        } else {
            setPinned(flag,!current.contains(flag))
        }
        reportPinChange(flag,from:current)
    }

    func movePin(_ flag:Flag,by offset:Int) {
        guard offset == 1 || offset == -1, let current = config.pinned,
              let index = current.firstIndex(of:flag), current.indices.contains(index+offset) else { return }
        var updated = current
        updated.swapAt(index,index+offset)
        config.pinned = updated
        reportPinChange(flag,from:current)
    }

    private func reportPinChange(_ flag:Flag,from previous:[Flag]) {
        let pinned = config.pinned ?? []
        guard pinned != previous else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        guard UIAccessibility.isVoiceOverRunning else { return }
        let status: String
        if let i = pinned.firstIndex(of:flag) {
            status = tr("Закреплено, \(i+1) из \(pinned.count)","Pinned, \(i+1) of \(pinned.count)")
        } else { status = tr("Откреплено","Unpinned") }
        UIAccessibility.post(notification:.announcement,argument:flag.quickLabel + ". " + status)
    }
}

struct PinMoves: View {
    let flag:Flag
    let pinned:[Flag]
    var body: some View {
        if let index = pinned.firstIndex(of:flag) {
            if index > 0 {
                Button { Model.shared.movePin(flag,by:-1) } label: {
                    Label(tr("Переместить выше","Move up"),systemImage:"arrow.up")
                }
            }
            if index+1 < pinned.count {
                Button { Model.shared.movePin(flag,by:1) } label: {
                    Label(tr("Переместить ниже","Move down"),systemImage:"arrow.down")
                }
            }
        }
    }
}

struct PinReplacements: View {
    let flag:Flag
    let pinned:[Flag]
    var body: some View {
        ForEach(pinned,id:\.self) { previous in
            Button(previous.quickLabel) { Model.shared.changePin(flag,replacing:previous) }
        }
    }
}

struct PinAction: ViewModifier {
    let flag:Flag
    @ObservedObject var model = Model.shared
    @State private var replacing = false
    @ViewBuilder func body(content:Content) -> some View {
        if flag.canPin {
            let pinned = model.config.pinned ?? []
            let active = pinned.contains(flag)
            let full = !active && pinned.count >= 5
            let title = full ? tr("Заменить закрепление","Replace a pin"):
                (active ? tr("Открепить","Unpin"):tr("Закрепить в JerkTok","Pin to JerkTok"))
            content.contextMenu {
                if full {
                    Menu {
                        PinReplacements(flag:flag,pinned:pinned)
                    } label: { Label(title,systemImage:"arrow.left.arrow.right") }
                } else {
                    Button { model.changePin(flag) } label: {
                        Label(title,systemImage:active ? "pin.slash":"pin")
                    }
                    if active { PinMoves(flag:flag,pinned:pinned) }
                }
            }
            .accessibilityAction(named:Text(title)) {
                if full { replacing = true } else { model.changePin(flag) }
            }
            .confirmationDialog(tr("Что заменить?","Which pin should be replaced?"),
                                isPresented:$replacing,titleVisibility:.visible) {
                PinReplacements(flag:flag,pinned:pinned)
                Button(tr("Отмена","Cancel"),role:.cancel) {}
            }
        } else { content }
    }
}

struct SettingLine: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.dynamicTypeSize) var size
    let flag: Flag
    let symbol: String?
    let hint: String?
    var title: String?
    init(_ flag: Flag,symbol:String? = nil,hint:String? = nil,title: String? = nil) {
        self.flag = flag; self.symbol = symbol; self.hint = hint; self.title = title
    }
    var body: some View {
        let pinned = model.config.pinned?.contains(flag) == true
        let name = title ?? flag.title
        let value = model.toggle(flag)
        SettingValue {
            // Keep the label and the native switch as separate hit areas. Adding
            // a gesture to the entire row also fires it when the switch is tapped.
            Button {
                withAnimation(reduced ? nil:.easeInOut(duration:0.18)) { value.wrappedValue.toggle() }
            } label: {
                HStack(alignment:hint == nil ? .center:.top,spacing:12) {
                    if let symbol, !size.isAccessibilitySize {
                        Image(systemName:symbol).font(.system(size:18,weight:.regular))
                            .frame(width:22,height:21)
                    }
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:5) {
                            Text(name).fixedSize(horizontal:false,vertical:true)
                            if pinned && title == nil {
                                Image(systemName:"pin.fill").font(.caption2).foregroundColor(.secondary)
                            }
                        }
                        if let hint {
                            Text(hint).tokFont(13).foregroundColor(TokPalette.detail)
                                .fixedSize(horizontal:false,vertical:true).lineSpacing(1)
                        }
                    }
                }
                .foregroundColor(.primary).multilineTextAlignment(.leading)
                .padding(.vertical,hint == nil ? 9:12)
                .frame(maxWidth:.infinity,minHeight:50,alignment:.leading)
                .contentShape(Rectangle())
            }.buttonStyle(RowPress())
        } value: {
            HStack(spacing:8) {
                if size.isAccessibilitySize {
                    Button { value.wrappedValue.toggle() } label: {
                        Text(value.wrappedValue ? tr("Вкл.","On"):tr("Выкл.","Off"))
                            .font(.footnote.weight(.medium)).foregroundColor(TokPalette.detail)
                            .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(RowPress())
                }
                Toggle(name,isOn:value).labelsHidden().toggleStyle(.switch).fixedSize()
                    .tint(model.config.customColor == nil ? model.config.tint:model.config.readableTint)
                    .frame(minHeight:44).contentShape(Rectangle())
            }.padding(.bottom,size.isAccessibilitySize ? 10:0)
        }
        .accessibilityRepresentation {
            Toggle(name,isOn:value)
                .accessibilityHint([hint,pinned ? tr("Закреплено","Pinned"):nil].compactMap { $0 }.joined(separator:" "))
                .accessibilityIdentifier("JerkTok.setting."+flag.rawValue)
        }
        .modifier(PinAction(flag:flag))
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
        Image(systemName:"chevron.right").font(.system(size:14,weight:.medium))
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
            SettingValue {
                Text(title)
            } value: {
                Text(label(draft ?? value)).font(.subheadline.weight(.medium)).monospacedDigit().foregroundColor(.secondary)
            }.accessibilityHidden(true)
            Slider(value:sliding,in:range,step:step,onEditingChanged:{ moving in
                if moving { tracking = true } else { commit() }
            }).accessibilityLabel(title).accessibilityValue(label(draft ?? value))
        }.padding(.top,13).padding(.bottom,9).onDisappear { if tracking { commit() } }
    }
}

struct SearchLine: View {
    let placeholder: String
    @Binding var text: String
    @FocusState.Binding var focus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let short = size.isAccessibilitySize ? tr("Поиск","Search"):placeholder
        HStack(spacing:11) {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").font(.system(size:16,weight:.medium)).foregroundColor(.secondary)
                    .frame(minHeight:44).contentShape(Rectangle()).onTapGesture { focus = true }.accessibilityHidden(true)
                TextField("",text:$text,prompt:Text(short).foregroundColor(TokPalette.detail)).focused($focus)
                    .submitLabel(.search).textInputAutocapitalization(.never).disableAutocorrection(true)
                    .onSubmit { focus = false }
                    .tokFont(16).frame(minHeight:44).contentShape(Rectangle()).onTapGesture { focus = true }
                    .accessibilityLabel(placeholder).accessibilityIdentifier("JerkTok.search")
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName:"xmark.circle.fill").font(.system(size:18)).foregroundColor(.secondary)
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(tr("Очистить","Clear"))
                }
            }.padding(.leading,13).padding(.trailing,6).frame(minHeight:44)
                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:9,style:.continuous))
            if focus {
                Button { text = ""; focus = false } label: {
                    if size.isAccessibilitySize { Image(systemName:"xmark").font(.system(size:18,weight:.medium)) }
                    else { Text(tr("Отмена","Cancel")).font(.subheadline.weight(.medium)) }
                }
                    .accessibilityLabel(tr("Отмена","Cancel"))
                    .foregroundColor(.primary).frame(minWidth:44,minHeight:44)
                    .transition(.move(edge:.trailing).combined(with:.opacity))
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.18),value:focus)
            .onDisappear { focus = false }
            .id("JerkTok.search")
    }
}
