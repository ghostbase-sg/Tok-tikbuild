import UIKit
import SwiftUI

struct AvatarShape: Shape {
    var kind: AvatarStyle
    var radius: Double
    var animatableData: Double {
        get { radius }
        set { radius = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width,rect.height)
        if kind == .cookie {
            var p = Path()
            for step in 0...200 {
                let t = Double(step) * .pi / 100
                let r = Double(side) * (0.462 + 0.036*cos(t*10))
                let point = CGPoint(x:rect.midX + CGFloat(cos(t)*r),y:rect.midY + CGFloat(sin(t)*r))
                if step == 0 { p.move(to:point) } else { p.addLine(to:point) }
            }
            p.closeSubpath()
            return p
        }
        let fraction: CGFloat
        switch kind {
        case .circle,.system: fraction = 0.5
        case .square: fraction = 0
        case .soft: fraction = 0.24
        case .custom: fraction = CGFloat(radius)
        case .cookie: fraction = 0
        }
        return Path(roundedRect:rect,cornerRadius:fraction*side,style:.continuous)
    }
}

struct FacePreview: View {
    let kind: AvatarStyle
    let radius: Double
    let own: Bool
    var body: some View {
        let shape = AvatarShape(kind:kind,radius:radius)
        let colors: [Color] = own ? [.indigo,.pink,.orange] : [.teal,.cyan,.blue]
        ZStack {
            shape.stroke(AngularGradient(colors:colors+[colors[0]],center:.center),lineWidth:3)
            shape.fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing)).padding(5)
            Image(systemName:own ? "person.fill":"person.2.fill").font(.title).foregroundColor(.white)
        }.frame(width:74,height:74)
    }
}

struct DockItem: Identifiable {
    let id: Int
    let name: String
    let image: UIImage?
}

struct DockView: View {
    let items: [DockItem]
    let selected: Int
    let config: Settings
    let activate: (Int) -> Void
    var body: some View {
        let row = HStack(spacing:0) {
            ForEach(items) { item in
                Button { activate(item.id) } label: {
                    VStack(spacing:3) {
                        if let icon = item.image {
                            Image(uiImage:icon).renderingMode(.template).resizable().scaledToFit().frame(width:23,height:23)
                        } else { Image(systemName:"circle").frame(width:23,height:23) }
                        if !config[.noTitles] { Text(item.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7) }
                    }
                    .foregroundColor(item.id == selected ? config.accent.color : .primary)
                    .frame(maxWidth:config[.centered] ? 74:.infinity,minHeight:49)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(item.id == selected ? .isSelected:[])
            }
        }.frame(maxWidth:.infinity)
        if config[.glass] {
            if #available(iOS 26.0,*) {
                row.padding(.horizontal,6).glassEffect(.regular,in:Capsule()).padding(.horizontal,8)
            } else {
                row.background(.ultraThinMaterial,in:Capsule()).padding(.horizontal,8)
            }
        } else {
            row.background(Color(uiColor:.systemBackground))
        }
    }
}

func ordered(_ items: [DockItem], _ config: Settings) -> [DockItem] {
    let hidden = Set(config[.hiddenTabs].map(normal))
    let order = config[.tabOrder].map(normal)
    let visible = items.filter { !hidden.contains(normal($0.name)) }
    guard !visible.isEmpty else { return items }
    return visible.sorted {
        let left = order.firstIndex(of:normal($0.name)) ?? .max
        let right = order.firstIndex(of:normal($1.name)) ?? .max
        return left == right ? $0.id < $1.id : left < right
    }
}
struct AppearanceView: View {
    @ObservedObject var model = Model.shared
    @State private var selected = 0
    @State private var own = true
    var body: some View {
        SettingsPage {
            Card {
                SettingLine(.oled)
                HStack {
                    Text(tr("Акцент","Accent")).font(.subheadline)
                    Spacer()
                    ForEach(Tint.allCases,id:\.self) { t in
                        Button { model.config.accent = t } label: {
                            Circle().fill(t.color).frame(width:30,height:30)
                                .overlay { if t == model.config.accent { Image(systemName:"checkmark").font(.footnote.bold()).foregroundColor(.white) } }
                                .frame(minHeight:44)
                        }.buttonStyle(.plain).accessibilityLabel(t.title)
                    }
                }
            }
            Card {
                HStack(spacing:45) {
                    ForEach([true,false],id:\.self) { mine in
                        Button { own = mine } label: {
                            VStack(spacing:10) {
                                FacePreview(kind:mine ? model.config.mine:model.config.others,
                                            radius:mine ? model.config.myRadius:model.config.otherRadius,own:mine)
                                Text(mine ? tr("Моя","Mine"):tr("Другие","Others")).font(.subheadline)
                                    .foregroundColor(own == mine ? model.config.accent.color:.secondary)
                            }
                        }.buttonStyle(.plain)
                    }
                }.frame(maxWidth:.infinity).padding(.vertical,10)
                Picker(tr("Форма","Shape"),selection:own ? $model.config.mine:$model.config.others) {
                    ForEach(AvatarStyle.allCases,id:\.self) { kind in Text(kind.title).tag(kind) }
                }.pickerStyle(.menu).frame(maxWidth:.infinity,minHeight:44)
                if (own ? model.config.mine:model.config.others) == .custom {
                    Slider(value:own ? $model.config.myRadius:$model.config.otherRadius,in:0...0.5,step:0.01) {
                        Text(tr("Радиус","Radius"))
                    }
                }
                if own {
                    HStack {
                        Text("@").foregroundColor(.secondary)
                        TextField(tr("Мой ник для распознавания","My username for matching"),text:Binding(
                            get:{ model.config[.myHandle].first ?? "" },
                            set:{ model.config[.myHandle] = [account($0)] }))
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                    }.frame(minHeight:46)
                }
            }
            Card {
                Switches([.dock])
                if model.config[.dock] {
                    let defaults = TabLayout.names.isEmpty ? [tr("Главная","Home"),tr("Друзья","Friends"),"+",tr("Входящие","Inbox"),tr("Профиль","Profile")]:TabLayout.names
                    let symbols = ["house.fill","person.2.fill","plus.rectangle.fill","bubble.left.fill","person.crop.circle"]
                    let samples = defaults.indices.map { DockItem(id:$0,name:defaults[$0],image:UIImage(systemName:symbols[min($0,symbols.count-1)])) }
                    DockView(items:ordered(samples,model.config),selected:selected,config:model.config) { selected = $0 }
                        .padding(.vertical,6)
                    Switches([.glass,.centered,.noTitles])
                    ListLink(.hiddenTabs)
                    ListLink(.tabOrder)
                }
            }
            Card(tr("Верхняя панель","Header")) {
                Switches([.hideTako,.hideSearch,.hideLive])
                ListLink(.topTabs)
            }
            Card { SettingLine(.profileStats) }
        }
        .animation(.easeInOut(duration:0.22),value:model.config[.dock])
        .animation(.easeInOut(duration:0.22),value:own)
        .animation(.easeInOut(duration:0.22),value:model.config.mine)
        .animation(.easeInOut(duration:0.22),value:model.config.others)
    }
}
