import SwiftUI

/// A resizable illustration shared by the small live settings previews.
struct TwilightPreview: View {
    private static let sky = Gradient(colors:[Color(red:0.11,green:0.13,blue:0.30),
        Color(red:0.57,green:0.33,blue:0.56),Color(red:0.99,green:0.56,blue:0.38)])
    private static let sun = Gradient(colors:[Color(red:1,green:0.93,blue:0.73),
        Color(red:1,green:0.55,blue:0.34)])
    var body: some View {
        Canvas { context,size in
            let w = size.width, h = size.height
            func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:w*x,y:h*y) }
            let area = CGRect(origin:.zero,size:size)
            context.fill(Path(area),with:.linearGradient(Self.sky,startPoint:point(0.5,-0.1),endPoint:point(0.5,0.65)))
            let r = min(w,h) * 0.19
            let center = point(0.60,0.45)
            let sun = CGRect(x:center.x-r,y:center.y-r,width:2*r,height:2*r)
            context.fill(Path(area),with:.radialGradient(Gradient(colors:[.orange.opacity(0.58),.clear]),center:center,
                                                          startRadius:r,endRadius:w*0.52))
            context.fill(Path(ellipseIn:sun),with:.linearGradient(Self.sun,startPoint:point(0.5,0.28),endPoint:point(0.5,0.65)))
            for (x,y) in [(0.23,0.18),(0.80,0.25),(0.10,0.25),(0.42,0.09),(0.34,0.24),(0.89,0.05)] {
                let p = point(x,y)
                context.fill(Path(ellipseIn:CGRect(origin:p,size:CGSize(width:1.6,height:1.6))),with:.color(.white.opacity(0.68)))
            }
            func ridge(_ coordinates:[(CGFloat,CGFloat)],_ color:Color) {
                var path = Path()
                path.move(to:point(0,1))
                for (x,y) in coordinates { path.addLine(to:point(x,y)) }
                path.addLine(to:point(1,1))
                path.closeSubpath()
                context.fill(path,with:.color(color))
            }
            ridge([(0,0.43),(0.12,0.35),(0.24,0.49),(0.33,0.44),(0.55,0.58),(0.65,0.5),(0.72,0.52),(0.90,0.31),(1,0.39)],
                  Color(red:0.40,green:0.24,blue:0.41))
            ridge([(0,0.62),(0.08,0.58),(0.2,0.65),(0.35,0.52),(0.45,0.62),(0.65,0.7),(0.86,0.47),(1,0.56)],
                  Color(red:0.21,green:0.15,blue:0.30))
            ridge([(0,0.65),(0.15,0.72),(0.26,0.68),(0.46,0.81),(0.58,0.83),(0.70,0.74),(0.85,0.70),(1,0.57)],
                  Color(red:0.10,green:0.10,blue:0.18))
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

private struct OverlayAction: Identifiable {
    let name: BilingualLabel
    let icon: String
    let hidden: Flag
    let counter: Flag
    let count: String
    var id: String { hidden.rawValue }
    static let all = [
        OverlayAction(name:BilingualLabel("Лайки","Likes"),icon:"heart.fill",hidden:.likes,counter:.likeCount,count:"942"),
        OverlayAction(name:BilingualLabel("Комментарии","Comments"),icon:"text.bubble.fill",hidden:.comments,counter:.commentCount,count:"35"),
        OverlayAction(name:BilingualLabel("Избранное","Favorites"),icon:"bookmark.fill",hidden:.saves,counter:.saveCount,count:"64"),
        OverlayAction(name:BilingualLabel("Отправка","Shares"),icon:"arrowshape.turn.up.right.fill",hidden:.shares,counter:.shareCount,count:"12")
    ]
}

private struct OverlayPreview: View {
    let settings: Settings
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var cleared = false
    var body: some View {
        ZStack(alignment:.bottomLeading) {
            TwilightPreview()
            LinearGradient(colors:[.clear,.black.opacity(0.52)],startPoint:.center,endPoint:.bottom)
            if !cleared {
                VStack(alignment:.leading,spacing:7) {
                    if !settings[.hideRepost] { pill("arrow.2.squarepath",tr("Репост","Repost")) }
                    if !settings[.hideLocation] { pill("mappin",tr("Альпы","The Alps")) }
                    if !settings[.author] { Text("@sunrise").font(.subheadline.weight(.bold)) }
                    if !settings[.description] {
                        Text(tr("Встречаем рассвет  #горы","Waiting for sunrise  #mountains")).font(.footnote.weight(.medium))
                    }
                    if !settings[.music] {
                        Label(tr("Оригинальный звук","Original sound"),systemImage:"music.note").font(.caption)
                    }
                }.lineLimit(1).minimumScaleFactor(0.8).padding(.leading,16).padding(.trailing,65).padding(.bottom,19)
                HStack {
                    Spacer()
                    VStack(spacing:10) {
                        if !settings[.hideAvatar] || !settings[.hideFollow] {
                            ZStack(alignment:.bottom) {
                                if !settings[.hideAvatar] {
                                    TwilightPreview().frame(width:31,height:31).clipShape(Circle())
                                        .overlay(Circle().strokeBorder(.white,lineWidth:1)).padding(.bottom,6)
                                }
                                if !settings[.hideFollow] {
                                    Image(systemName:"plus").font(.system(size:8,weight:.heavy))
                                        .frame(width:14,height:14).background(TokPalette.coral,in:Circle())
                                }
                            }
                        }
                        ForEach(OverlayAction.all) { item in
                            if !settings[item.hidden] || !settings[item.counter] {
                                VStack(spacing:2) {
                                    Image(systemName:item.icon).font(.system(size:19))
                                        .opacity(settings[item.hidden] ? 0:1)
                                    // The live button keeps its label's space when only the count is hidden.
                                    Text(item.count).font(.system(size:10,weight:.semibold))
                                        .opacity(settings[item.counter] ? 0:1)
                                }
                            }
                        }
                        if !settings[.hideDisc] {
                            Image(systemName:"music.note").font(.caption).frame(width:24,height:24)
                                .background(.black.opacity(0.7),in:Circle()).overlay(Circle().strokeBorder(.white.opacity(0.35)))
                        }
                    }.frame(width:36).padding(.trailing,10).padding(.bottom,15)
                }
            }
        }
        .foregroundColor(.white).accessibilityHidden(true).frame(height:286)
        .overlay(alignment:.topLeading) {
            Button {
                withAnimation(reduced ? nil:.easeInOut(duration:0.18)) { cleared.toggle() }
            } label: {
                Label(cleared ? tr("Вернуть элементы","Show controls"):tr("Скрыть в примере","Hide in preview"),
                      systemImage:cleared ? "eye":"eye.slash")
                    .tokFont(13,weight:570).foregroundColor(.white)
                    .padding(.horizontal,11).padding(.vertical,7)
                    .background(Color.black.opacity(0.32),in:Capsule())
                    .frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(RowPress()).padding(4)
                .accessibilityLabel(cleared ? tr("Показать элементы в примере","Show controls in the preview"):
                                              tr("Скрыть элементы в примере","Hide controls in the preview"))
        }
        .clipShape(RoundedRectangle(cornerRadius:11,style:.continuous))
        .animation(reduced ? nil:.easeInOut(duration:0.19),value:settings.enabled)
        // A temporary clean preview must not hide edits made below it.
        .onChange(of:settings.enabled) { _ in cleared = false }
    }
    private func pill(_ icon:String,_ text:String) -> some View {
        Label(text,systemImage:icon).font(.caption2.weight(.medium)).padding(.horizontal,7).padding(.vertical,4)
            .background(.white.opacity(0.14),in:RoundedRectangle(cornerRadius:5,style:.continuous))
    }
}

struct OverlaySettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.dynamicTypeSize) var size
    private var stacked: Bool { size >= .xxLarge }
    private var counters: [Flag] { OverlayAction.all.map(\.counter) }
    private var otherElements: [Flag] {
        [.author,.description,.music,.hideLocation,.hideAvatar,.hideFollow,.hideRepost,.hideDisc]
    }
    var body: some View {
        let c = model.config
        SettingsPage {
            Card {
                OverlayPreview(settings:c).dynamicTypeSize(...DynamicTypeSize.xLarge).padding(.top,12)
                countActions
                Divider()
                if !stacked {
                    HStack(spacing:0) {
                        Text(tr("Действие","Action")).frame(maxWidth:.infinity,alignment:.leading)
                        Text(tr("Кнопка","Button")).frame(width:72)
                        Text(tr("Счётчик","Count")).frame(width:72)
                    }.tokFont(13,weight:570).foregroundColor(TokPalette.detail)
                        .fixedSize(horizontal:false,vertical:true).padding(.vertical,9)
                        .accessibilityHidden(true)
                }
                ForEach(OverlayAction.all) { item in
                    if !stacked || item.id != OverlayAction.all.first?.id { Divider() }
                    if stacked {
                        VStack(alignment:.leading,spacing:6) {
                            Text(item.name.text).font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader)
                            HStack {
                                Text(tr("Кнопка","Button")).font(.footnote)
                                Spacer()
                                eye(item.hidden)
                            }
                            HStack {
                                Text(tr("Счётчик","Count")).font(.footnote)
                                Spacer()
                                eye(item.counter)
                            }
                        }.padding(.vertical,12)
                    } else {
                        HStack(spacing:0) {
                            Text(item.name.text).tokFont(15)
                                .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                            eye(item.hidden)
                            eye(item.counter)
                        }.padding(.vertical,3)
                    }
                }
            }
            Card {
                SettingLine(.focusMode,hint:c[.focusMode] ? postMenuHint:
                             tr("Временно скрывать все элементы через меню видео.",
                                "Temporarily hide all controls from the video menu."))
                if c[.focusMode] {
                    Note(tr("Чтобы вернуть интерфейс, нажмите на значок глаза.",
                            "Tap the eye to bring the controls back.")).padding(.bottom,12)
                }
            }
            Card(tr("Скрыть на видео","Hide on videos")) {
                Switches(otherElements)
            }
            if otherElements.contains(where:{ c[$0] }) || OverlayAction.all.contains(where:{ c[$0.hidden] }) {
                Button(tr("Показать все элементы на видео","Show all video controls and details")) {
                    var config = model.config
                    for flag in Panel.overlays.flags where flag != .focusMode { config[flag] = false }
                    model.config = config
                }.multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:50)
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.18),value:c[.focusMode])
    }

    @ViewBuilder private var countActions: some View {
        let total = counters.count
        let hidden = counters.filter { model.config[$0] }.count
        let summary = VStack(alignment:.leading,spacing:3) {
            Text(tr("Все счётчики","All counts")).tokFont(15,weight:600)
            Text(tr("Скрыто \(hidden) из \(total)","\(hidden) of \(total) hidden"))
                .tokFont(13).monospacedDigit().foregroundColor(TokPalette.detail)
        }.fixedSize(horizontal:false,vertical:true).accessibilityElement(children:.combine)
        let actions = SettingChoices(spacing:6) {
            countAction(hide:true,available:hidden < total)
            countAction(hide:false,available:hidden > 0)
        }
        VStack(alignment:.leading,spacing:6) {
            if stacked {
                summary
                actions
            } else {
                HStack(spacing:8) {
                    summary.frame(maxWidth:.infinity,alignment:.leading)
                    actions
                }
            }
        }.padding(.vertical,10).indexed("allCounts")
    }

    private func countAction(hide: Bool,available: Bool) -> some View {
        Button {
            // Commit the four count flags in a single update. The visibility
            // of buttons, captions, profile controls and other UI is independent.
            var next = model.config
            for flag in counters { next[flag] = hide }
            model.config = next
        } label: {
            Text(hide ? tr("Скрыть","Hide"):tr("Показать","Show"))
                .tokFont(14,weight:590).fixedSize(horizontal:false,vertical:true)
                .foregroundColor(available ? .primary:TokPalette.detail)
                .padding(.horizontal,10).padding(.vertical,7)
                .background(Color.primary.opacity(available ? 0.075:0.025),in:RoundedRectangle(cornerRadius:8))
                .frame(minWidth:48,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(RowPress()).disabled(!available)
            .accessibilityLabel(hide ? tr("Скрыть все счётчики","Hide all counts"):tr("Показать все счётчики","Show all counts"))
            .accessibilityHint(tr("Кнопки останутся без изменений","Button visibility stays the same"))
            .accessibilityIdentifier(hide ? "JerkTok.hideCounts":"JerkTok.showCounts")
    }

    private func eye(_ flag:Flag) -> some View {
        let hidden = model.config[flag]
        let state = hidden ? tr("Скрыто","Hidden"):tr("Видно","Visible")
        return Button {
            withAnimation(reduced ? nil:.easeOut(duration:0.18)) { model.config[flag].toggle() }
        } label: {
            VStack(spacing:2) {
                Image(systemName:hidden ? "eye.slash":"eye.fill")
                    .font(.system(size:17,weight:.medium)).frame(height:20)
                Text(state).tokFont(12,weight:520).fixedSize(horizontal:false,vertical:true)
            }
            .foregroundColor(hidden ? TokPalette.detail:.primary)
            .frame(width:stacked ? nil:72).frame(minWidth:60,minHeight:48).contentShape(Rectangle())
        }.buttonStyle(RowPress())
            .accessibilityIdentifier("JerkTok.setting."+flag.rawValue)
            .accessibilityLabel(flag.title)
            .accessibilityValue(state)
            .accessibilityHint(hidden ? tr("Показать","Show"):tr("Скрыть","Hide"))
            .modifier(PinAction(flag:flag))
            .indexed(flag.rawValue)
    }
}
