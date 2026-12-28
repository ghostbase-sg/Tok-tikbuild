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
                                    if !settings[item.hidden] { Image(systemName:item.icon).font(.system(size:19)) }
                                    if !settings[item.counter] { Text(item.count).font(.system(size:10,weight:.semibold)) }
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
                Label(cleared ? tr("Вернуть в превью","Restore preview"):tr("Очистить превью","Clear preview"),
                      systemImage:cleared ? "eye":"eye.slash")
                    .font(.caption.weight(.medium)).foregroundColor(.white).padding(.horizontal,11).frame(height:31)
                    .background(.black.opacity(0.45),in:Capsule()).frame(minHeight:44)
            }.buttonStyle(RowPress()).padding(.top,5).padding(.leading,12)
                .accessibilityHint(tr("Только в предпросмотре","Preview only"))
        }
        .clipShape(RoundedRectangle(cornerRadius:17,style:.continuous))
        .animation(reduced ? nil:.easeInOut(duration:0.19),value:settings.enabled)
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
    private var toggles: [Flag] { Panel.overlays.flags.filter { $0 != .focusMode } }
    var body: some View {
        let c = model.config
        SettingsPage {
            OverlayPreview(settings:c).dynamicTypeSize(...DynamicTypeSize.xLarge)
            Card {
                SettingLine(.focusMode,symbol:"eye.slash",hint:tr("Добавить действие в меню ролика. Коснитесь глаза на видео, чтобы вернуть интерфейс.",
                                                                "Add this action to the video menu. Tap the eye to bring the controls back."))
            }
            Card(tr("Видимость в ленте","Visibility in the feed")) {
                if !size.isAccessibilitySize {
                    HStack(spacing:0) {
                        Text(tr("Показывать","Show")).frame(maxWidth:.infinity,alignment:.leading)
                        Text(tr("Кнопка","Button")).frame(width:72)
                        Text(tr("Число","Count")).frame(width:72)
                    }.font(.caption.weight(.medium)).foregroundColor(.secondary).padding(.vertical,12)
                }
                ForEach(OverlayAction.all) { item in
                    if !size.isAccessibilitySize || item.id != OverlayAction.all.first?.id { Divider() }
                    if size.isAccessibilitySize {
                        VStack(alignment:.leading,spacing:6) {
                            Text(item.name.text).font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader)
                            HStack {
                                Text(tr("Кнопка","Button")).font(.footnote)
                                Spacer()
                                eye(item.hidden)
                            }
                            HStack {
                                Text(tr("Число","Count")).font(.footnote)
                                Spacer()
                                eye(item.counter)
                            }
                        }.padding(.vertical,12)
                    } else {
                        HStack(spacing:0) {
                            HStack(spacing:9) {
                                Image(systemName:item.icon).font(.system(size:16)).frame(width:19)
                                Text(item.name.text).font(.subheadline.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            eye(item.hidden)
                            eye(item.counter)
                        }.padding(.vertical,3)
                    }
                }
            }
            Card(tr("Скрыть текст","Hide text")) { Switches([.author,.description,.music,.hideLocation]) }
            Card(tr("Скрыть элементы","Hide controls")) { Switches([.hideAvatar,.hideFollow,.hideRepost,.hideDisc]) }
            if toggles.contains(where:{ c[$0] }) {
                Button(tr("Вернуть все элементы","Show all controls")) {
                    var config = model.config
                    for flag in toggles { config[flag] = false }
                    model.config = config
                }.frame(maxWidth:.infinity,minHeight:50)
            }
        }
    }
    private func eye(_ flag:Flag) -> some View {
        let hidden = model.config[flag]
        return Button {
            withAnimation(reduced ? nil:.easeOut(duration:0.18)) { model.config[flag] = !hidden }
        } label: {
            Image(systemName:hidden ? "eye.slash":"eye.fill")
                .font(.system(size:17,weight:.medium)).foregroundColor(hidden ? .secondary:.primary)
                .frame(width:50,height:32)
                .background(hidden ? Color.secondary.opacity(0.07):model.config.readableTint.opacity(0.14),in:Capsule())
                .frame(width:72,height:44).contentShape(Rectangle())
        }.buttonStyle(RowPress())
            .accessibilityIdentifier("JerkTok.setting."+flag.rawValue)
            .accessibilityLabel(flag.title)
            .accessibilityValue(hidden ? tr("Скрыто","Hidden"):tr("Видно","Visible"))
            .accessibilityHint(hidden ? tr("Показать","Show"):tr("Скрыть","Hide"))
            .modifier(PinAction(flag:flag))
            .indexed(flag.rawValue)
    }
}
