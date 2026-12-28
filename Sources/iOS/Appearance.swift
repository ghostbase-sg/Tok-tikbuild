import UIKit
import SwiftUI

struct AvatarShape: Shape {
    var kind: AvatarStyle
    var radius: Double
    var animatableData: Double {
        get { radius }
        set { radius = newValue }
    }
    // A unit path is reused by thumbnails, full-size avatars and their rings.
    // Cubic tangents keep the ten lobes smooth even on a large profile picture.
    private static let cookie:Path = {
        let steps = 40
        let delta = 2*CGFloat.pi/CGFloat(steps)
        func point(_ angle:CGFloat) -> CGPoint {
            let r = 0.465+0.035*cos(10*angle)
            return CGPoint(x:0.5+r*cos(angle),y:0.5+r*sin(angle))
        }
        func tangent(_ angle:CGFloat,_ direction:CGFloat) -> CGPoint {
            let r = 0.465+0.035*cos(10*angle), d = -0.35*sin(10*angle)
            let k = direction*delta/3
            let p = point(angle)
            return CGPoint(x:p.x+k*(d*cos(angle)-r*sin(angle)),y:p.y+k*(d*sin(angle)+r*cos(angle)))
        }
        var result = Path()
        result.move(to:point(0))
        for index in 1...steps {
            let t = CGFloat(index)*delta
            result.addCurve(to:point(t),control1:tangent(t-delta,1),control2:tangent(t,-1))
        }
        result.closeSubpath()
        return result
    }()
    func path(in rect:CGRect) -> Path {
        guard !rect.isEmpty else { return Path() }
        switch kind {
        case .circle,.system: return Path(ellipseIn:rect)
        case .square: return Path(rect)
        case .soft: return Path(roundedRect:rect,cornerRadius:min(rect.width,rect.height)*0.24,style:.continuous)
        case .custom:
            if radius >= 0.5 { return Path(ellipseIn:rect) }
            return Path(roundedRect:rect,cornerRadius:min(rect.width,rect.height)*CGFloat(max(0,radius)),style:.circular)
        case .cookie:
            let side = min(rect.width,rect.height)
            let tx = rect.midX-side/2, ty = rect.midY-side/2
            return Self.cookie.applying(CGAffineTransform(a:side,b:0,c:0,d:side,tx:tx,ty:ty))
        }
    }
}

struct DockItem: Identifiable {
    let id: Int
    let name: String
    let image: UIImage?
}

struct DockView: View {
    let items:[DockItem]
    let selected:Int
    let config:Settings
    let activate:(Int) -> Void
    @Namespace private var highlight
    var body: some View {
        GeometryReader { proxy in
            let glass = config[.glass]
            let geometry = DockGeometry(available:proxy.size.width,count:items.count,config:config,reserveGlass:glass)
            let row = HStack(spacing:0) {
                ForEach(items) { item in
                    tab(item,step:geometry.step)
                }
            }
            if glass {
                if #available(iOS 26,*) {
                    row.padding(.horizontal,5).glassEffect(.regular,in:Capsule()).frame(maxWidth:.infinity)
                } else {
                    row.padding(.horizontal,5).background(.ultraThinMaterial,in:Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.17),lineWidth:0.6)).frame(maxWidth:.infinity)
                }
            } else {
                row.frame(maxWidth:.infinity).background(.black.opacity(0.82))
            }
        }.frame(height:57).padding(.bottom,config[.glass] ? 8:0).environment(\.colorScheme,.dark)
    }

    private func tab(_ item:DockItem,step:CGFloat) -> some View {
        let active = item.id == selected
        let scale = CGFloat(config.barScale ?? 1)
        let isCreate = TokTab.key(item.name) == "+"
        return Button { activate(item.id) } label: {
            ZStack(alignment:.top) {
                if config[.tabIndicator] && active {
                    Capsule().fill(config.tint).frame(width:19,height:3).matchedGeometryEffect(id:"tab",in:highlight)
                }
                VStack(spacing:1) {
                    if isCreate {
                        createIcon.scaleEffect(min(1.13,scale))
                    } else {
                        let custom = (config.tabIcons ?? .original).symbol(item.name)
                        Image(systemName:custom ?? TokTab.symbol(item.name)).symbolVariant(custom == nil && active ? .fill:.none)
                            .font(.system(size:18.5,weight:active && custom == nil ? .semibold:.medium))
                            .scaleEffect(scale).frame(height:26)
                        if !config[.noTitles] {
                            Text(TokTab.title(item.name)).font(.system(size:9,weight:active ? .semibold:.regular))
                                .lineLimit(1).minimumScaleFactor(0.70)
                        }
                    }
                }.frame(width:step,height:57)
            }.foregroundColor(.white.opacity(active ? 1:0.78)).contentShape(Rectangle())
        }.buttonStyle(RowPress())
            .accessibilityLabel(TokTab.title(item.name)).accessibilityAddTraits(active ? .isSelected:[])
    }
    private var createIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius:6).fill(TokPalette.ice).offset(x:-3.5)
            RoundedRectangle(cornerRadius:6).fill(TokPalette.coral).offset(x:3.5)
            RoundedRectangle(cornerRadius:6).fill(.white)
            Image(systemName:"plus").font(.system(size:14,weight:.bold)).foregroundColor(.black)
        }.frame(width:28,height:21)
    }
}

func ordered(_ items:[DockItem],_ config:Settings) -> [DockItem] {
    let hidden = Set(config[.hiddenTabs].map(TokTab.key))
    let order = config[.tabOrder].map(TokTab.key)
    let visible = items.filter { !hidden.contains(TokTab.key($0.name)) }
    guard !visible.isEmpty else { return items }
    if order.isEmpty { return visible }
    return visible.sorted {
        let left = order.firstIndex(of:TokTab.key($0.name)) ?? .max
        let right = order.firstIndex(of:TokTab.key($1.name)) ?? .max
        return left == right ? $0.id < $1.id:left < right
    }
}

struct AppearanceView: View {
    var body: some View {
        SettingsPage {
            ThemeControls()
            AvatarControls()
            DockControls()
            HeaderControls()
            Card(tr("Профиль","Profile")) {
                SettingLine(.profileStats,symbol:"chart.bar",hint:tr("Добавить показатели прямо на обложки публикаций.",
                                                                   "Show available stats on post covers."))
            }
            Card {
                NavigationLink { PanelScreen(panel:.overlays) } label: {
                    HStack(spacing:12) {
                        Image(systemName:Panel.overlays.icon).font(.system(size:17)).frame(width:22)
                        Text(Panel.overlays.title)
                        Spacer(minLength:2)
                        NextArrow()
                    }.foregroundColor(.primary).frame(minHeight:53).contentShape(Rectangle())
                }.buttonStyle(RowPress())
            }
        }
    }
}
