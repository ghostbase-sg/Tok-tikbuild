// Only built for Simulator. Render the shipping views, with no imitation host UI or account data.
import UIKit
import SwiftUI

@main
final class Capture: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name:nil,sessionRole:session.role)
        config.delegateClass = Scene.self
        return config
    }
}
final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var directory: URL { FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0] }
    private var pages: [(String,Panel?,UIUserInterfaceStyle,LocaleChoice)] = [
        ("light",nil,.light,.ru), ("dark",nil,.dark,.en),
        ("privacy",.privacy,.dark,.ru), ("appearance",.look,.light,.ru),
        ("feed",.feed,.light,.en), ("messages",.inbox,.dark,.ru),
        ("confirmations",.confirm,.light,.ru), ("comments",.discussion,.dark,.en),
        ("preferences",.prefs,.light,.ru), ("installation",.prefs,.light,.ru),
        ("installationEN",.prefs,.dark,.en)
    ]
    func scene(_ scene:UIScene,willConnectTo session:UISceneSession,options connectionOptions:UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene:scene)
        next()
    }
    private func next() {
        guard let window else { return }
        guard !pages.isEmpty else {
            let path = directory.appendingPathComponent("result.txt")
            DispatchQueue.global(qos:.userInitiated).async {
                let result = LocalKeychain.check()
                let status: String
                switch result {
                case .success(privateGroup:true,prefixChanged:false): status = "PASS"
                default: status = "FAIL"
                }
                let report = "\(status) · production settings rendered\nSimulator Keychain · \(result)"
                try? report.write(to:path,atomically:true,encoding:.utf8)
            }
            return
        }
        let (file,page,theme,language) = pages.removeFirst()
        var config = Settings()
        config.language = language
        if page == .look { config.mine = .cookie; config.others = .soft; config[.dock] = true; config[.glass] = true }
        if page == .privacy { config[.ghost] = true; config[.active] = true; config[.profiles] = true }
        if page == .feed { config[.reposts] = true; config[.ads] = true }
        if page == .confirm { config[.likeVideo] = true; config[.follow] = true; config[.comment] = true }
        if page == .discussion { config[.blockMedia] = true; config[.copyText] = true }
        Model.shared.config = config
        window.overrideUserInterfaceStyle = theme
        if file.hasPrefix("installation") {
            window.rootViewController = UIHostingController(rootView:NavigationView {
                Installation().navigationBarTitleDisplayMode(.inline)
            }.navigationViewStyle(.stack))
        } else {
            window.rootViewController = UIHostingController(rootView:Root(page:page))
        }
        window.makeKeyAndVisible()
        DispatchQueue.main.asyncAfter(deadline:.now()+1.25) {
            window.layoutIfNeeded()
            var rendered = false
            let image = UIGraphicsImageRenderer(bounds:window.bounds).image { _ in
                rendered = window.drawHierarchy(in:window.bounds,afterScreenUpdates:true)
            }
            guard rendered, let data = image.pngData(), data.count > 15000 else { fatalError("Render failed") }
            try! data.write(to:self.directory.appendingPathComponent(file+".png"),options:.atomic)
            self.next()
        }
    }
}
