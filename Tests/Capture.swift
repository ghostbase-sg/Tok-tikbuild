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
        LoginAccess.shared.install()
        window?.rootViewController = UIHostingController(rootView:Root(page:.prefs))
        window?.makeKeyAndVisible()
    }
    private var started = false
    func sceneDidBecomeActive(_ scene:UIScene) {
        guard !started else { return }
        started = true
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { self.exerciseDiagnostics() }
    }

    private func checkSaveControl() {
        let control = UISwitch()
        var updates = 0
        control.addAction(UIAction { _ in updates += 1 },for:.valueChanged)
        control.isOn = true
        control.accessibilityLabel = "I agree to the terms"
        RememberLogin.deselect(control)
        precondition(updates == 0 && control.isOn)
        control.accessibilityLabel = "Save login info in iCloud Keychain"
        control.isEnabled = false
        RememberLogin.deselect(control)
        precondition(updates == 0 && control.isOn)
        control.isEnabled = true
        RememberLogin.deselect(control)
        RememberLogin.deselect(control)
        precondition(updates == 1 && !control.isOn)
    }

    // Exercise the real recorder twice across a simctl termination. The stall
    // below is confined to this Simulator test process.
    private func exerciseDiagnostics() {
        guard let window, window.isKeyWindow, LoginAccess.shared.attached(to:window)
        else { fatalError("Pre-login entry unavailable") }
        let journal = LoginJournal.shared
        if ProcessInfo.processInfo.arguments.contains("--record") {
            checkSaveControl()
            let old = LoginJournal.Snapshot(entries:[.init(seconds:0,code:.start,value:nil)])
            precondition(old.text.hasPrefix("JerkTok 1.0.0 (4)"))
            LoginAccess.shared.present(over:window)
            precondition(LoginAccess.shared.hasPanel)
            DispatchQueue.main.asyncAfter(deadline:.now()+1) {
                LoginAccess.shared.close()
                precondition(window.isKeyWindow && LoginAccess.shared.attached(to:window))
                journal.begin()
                self.awaitSignals([.mainResponding,.keychainReadback],remaining:60) {
                    Thread.sleep(forTimeInterval:9.5)
                    self.awaitSignals([.mainDelayed,.mainRecovered],remaining:24) {
                        self.exerciseWait(in:window)
                    }
                }
            }
        } else {
            journal.snapshotForExport { saved in
                let document = DiagnosticText(saved)
                let export = String(decoding:document.bytes,as:UTF8.self)
                guard !saved.recording, saved.entries.last?.code == .recoveredAfterRelaunch,
                      journal.persisted(saved.entries), export.contains("mainDelayed"),
                      export.contains("keychainReadback"), export.contains("waitProlonged"),
                      export.contains("spinnerReplaced"), export.contains("spinnerGone"),
                      export.hasPrefix("JerkTok 1.0.0 (5)"), !export.contains(Bundle.main.bundleIdentifier!),
                      !export.contains("SIMULATOR0"), !export.contains("://"), !export.contains("@")
                else { fatalError("Recovery or private export failed") }
                self.next()
            }
        }
    }
    // Use real UIKit spinners over our own settings view, with one replacement.
    // Unknown screens must allow only the menu, never navigation or a retry.
    private func exerciseWait(in window: UIWindow) {
        Model.shared.config.language = .ru
        let first = UIActivityIndicatorView(style:.large)
        first.center = window.center
        window.addSubview(first)
        first.startAnimating()
        awaitSignals([.spinnerVisible],remaining:12) {
            first.removeFromSuperview()
            let wheel = UIActivityIndicatorView(style:.large)
            wheel.center = window.center
            window.addSubview(wheel)
            wheel.startAnimating()
            self.awaitSignals([.spinnerReplaced,.spinnerOver15s,.waitProlonged],remaining:40) {
                precondition(LoginRecovery.shared.visible)
                precondition(!LoginAccess.shared.canReturn(in:window))
                window.layoutIfNeeded()
                let image = UIGraphicsImageRenderer(bounds:window.bounds).image { _ in
                    _ = window.drawHierarchy(in:window.bounds,afterScreenUpdates:true)
                }
                try! image.pngData()!.write(to:self.directory.appendingPathComponent("waiting.png"),options:.atomic)
                wheel.stopAnimating()
                self.awaitSignals([.spinnerGone],remaining:12) {
                    precondition(!LoginRecovery.shared.visible)
                    precondition(LoginJournal.shared.snapshot.entries.filter { $0.code == .waitProlonged }.count == 1)
                    wheel.removeFromSuperview()
                    try! "PASS".write(to:self.directory.appendingPathComponent("recorded.txt"),atomically:true,encoding:.utf8)
                }
            }
        }
    }

    private func awaitSignals(_ required: [LoginJournal.Signal], remaining: Int, ready: @escaping () -> Void) {
        let journal = LoginJournal.shared
        let current = journal.snapshot
        let codes = current.entries.map(\.code)
        if current.recording, !current.diskError, required.allSatisfy(codes.contains),
           journal.persisted(current.entries) { ready(); return }
        guard remaining > 0 else { fatalError("Timed out waiting for \(required), got \(codes)") }
        DispatchQueue.main.asyncAfter(deadline:.now()+1) {
            self.awaitSignals(required,remaining:remaining-1,ready:ready)
        }
    }
    private func next() {
        guard let window else { return }
        guard !pages.isEmpty else {
            let path = directory.appendingPathComponent("result.txt")
            DispatchQueue.global(qos:.userInitiated).async {
                let result = LocalKeychain.check()
                let status: String
                switch result {
                case let .success(access) where access.bundleSuffix == true && access.prefixMismatch == nil: status = "PASS"
                default: status = "FAIL"
                }
                let report = "\(status) · production settings rendered, spinner change, delay card, cleanup, stall and log recovery after relaunch\nSimulator Keychain · \(result)"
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
