import SwiftUI
import UIKit

// Only the stack embedded in JerkTok gets a custom header. A separate opaque
// strip keeps the scroll edge and the status bar the same color as the page.
private struct SettingsHeader<Actions:View>:ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var model = Model.shared
    let title:String
    let version:Bool
    let back:(() -> Void)?
    let backTitle:String?
    @ViewBuilder let actions:() -> Actions
    @State private var trailing:CGFloat = 44

    func body(content:Content) -> some View {
        VStack(spacing:0) {
            ZStack {
                HStack(spacing:0) {
                    Button(action:goBack) {
                        Image(systemName:"chevron.backward")
                            .font(.system(size:20,weight:.medium))
                            .foregroundColor(.primary)
                            .frame(width:44,height:46,alignment:.leading).contentShape(Rectangle())
                    }
                    .buttonStyle(RowPress())
                    .accessibilityLabel(backTitle ?? tr("Назад","Back"))
                    .accessibilityIdentifier("JerkTok.back")
                    Spacer(minLength:0)
                    HStack(spacing:4,content:actions)
                        .tokFont(15,weight:570)
                        .background(GeometryReader { proxy in
                            Color.clear.preference(key:ActionWidth.self,value:proxy.size.width)
                        })
                }
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(title).tokFont(17,weight:675)
                    if version {
                        Text(verbatim:JTRelease.build).tokFont(13,weight:540).monospacedDigit()
                            .foregroundColor(TokPalette.detail)
                            .accessibilityLabel(tr("Сборка ","Build ") + JTRelease.build)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal,max(44,trailing)+4)
                .accessibilityElement(children:.combine).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("JerkTok.title")
                .allowsHitTesting(false)
            }
            .padding(.horizontal,16)
            .frame(minHeight:46)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .background(TokPalette.background(scheme,oled:model.config[.oled]).ignoresSafeArea(edges:.top))
            .onPreferenceChange(ActionWidth.self) { value in
                let width = value.rounded(.up)
                if width != trailing { trailing = width }
            }
            .zIndex(1)
            content.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .background(CanvasColor())
        .background(LocalBackGesture().frame(width:0,height:0))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(true)
        .accessibilityAction(.escape,goBack)
    }
    private func goBack() { if let back { back() } else { dismiss() } }
}

private struct ActionWidth:PreferenceKey {
    static let defaultValue:CGFloat = 0
    static func reduce(value:inout CGFloat,nextValue:()->CGFloat) { value = max(value,nextValue()) }
}

extension View {
    func settingsHeader(_ title:String) -> some View {
        settingsHeader(title) { EmptyView() }
    }
    func settingsHeader<Actions:View>(_ title:String,version:Bool = false,back:(()->Void)? = nil,
                                      backTitle:String? = nil,@ViewBuilder actions:@escaping ()->Actions) -> some View {
        modifier(SettingsHeader(title:title,version:version,back:back,backTitle:backTitle,actions:actions))
    }
    @ViewBuilder func settingsScrollEdge() -> some View {
        if #available(iOS 26,*) { scrollEdgeEffectHidden(true,for:.top) }
        else { self }
    }
    @ViewBuilder func settingsListSurface() -> some View {
        if #available(iOS 16,*) {
            scrollContentBackground(.hidden).background(CanvasColor()).settingsScrollEdge()
        } else { self }
    }
}

// Hiding UINavigationBar also disables the edge swipe on some iOS releases.
// Restore the native recognizer for our pushed screens only. Never change
// the delegate of TikTok's enclosing navigation controller.
private struct LocalBackGesture:UIViewControllerRepresentable {
    func makeUIViewController(context:Context) -> CoordinatorView { CoordinatorView() }
    func updateUIViewController(_ controller:CoordinatorView,context:Context) {}
    static func dismantleUIViewController(_ controller:CoordinatorView,coordinator:()) { controller.detach() }

    final class CoordinatorView:UIViewController,UIGestureRecognizerDelegate {
        private weak var gesture:UIGestureRecognizer?
        private weak var previous:UIGestureRecognizerDelegate?
        private var wasEnabled = false

        override func viewDidAppear(_ animated:Bool) {
            super.viewDidAppear(animated)
            guard let nav = navigationController, nav.viewControllers.count > 1, nav.isNavigationBarHidden,
                  let top = nav.topViewController, let recognizer = nav.interactivePopGestureRecognizer,
                  view.isDescendant(of:top.view), recognizer.delegate !== self else { return }
            if let other = recognizer.delegate as? CoordinatorView { other.detach() }
            gesture = recognizer
            previous = recognizer.delegate
            wasEnabled = recognizer.isEnabled
            recognizer.delegate = self
            recognizer.isEnabled = true
        }
        override func viewDidDisappear(_ animated:Bool) {
            super.viewDidDisappear(animated)
            detach()
        }
        func detach() {
            if let gesture, gesture.delegate === self {
                gesture.delegate = previous
                gesture.isEnabled = wasEnabled
            }
            gesture = nil
            previous = nil
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer) -> Bool {
            guard gesture === gestureRecognizer, let nav = navigationController,
                  let top = nav.topViewController, viewIfLoaded?.isDescendant(of:top.view) == true else { return false }
            return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil && nav.presentedViewController == nil
        }
    }
}
