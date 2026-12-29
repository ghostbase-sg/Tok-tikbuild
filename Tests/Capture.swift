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
        ("commentBackground",.discussion,.light,.ru), ("commentBackgroundEN",.discussion,.dark,.en),
        ("postActions",.player,.dark,.ru), ("postRates",.player,.light,.en),
        ("compactComments",.discussion,.dark,.ru), ("largeComments",.discussion,.light,.en),
        ("downloads",.media,.light,.ru), ("downloadsEN",.media,.dark,.en),
        ("firstDownload",.media,.light,.ru), ("firstDownloadEN",.media,.dark,.en),
        ("quickDownload",.media,.dark,.ru), ("audioOnly",.media,.light,.ru),
        ("overlays",.overlays,.dark,.ru), ("player",.player,.light,.en),
        ("playerRU",.player,.dark,.ru), ("commentsRU",.discussion,.light,.ru),
        ("feedRU",.feed,.dark,.ru), ("links",.links,.light,.ru),
        ("messagesEN",.inbox,.light,.en), ("privacyEN",.privacy,.light,.en),
        ("confirmation",.confirm,.dark,.ru), ("confirmationEN",.confirm,.light,.en),
        ("avatars",.avatars,.light,.ru), ("tabs",.dock,.dark,.ru),
        ("toolPosition",.media,.dark,.ru), ("pinned",nil,.dark,.ru),
        ("appearanceEN",.look,.dark,.en),
        ("compact",nil,.light,.ru), ("compactDownloads",.media,.dark,.ru),
        ("compactLook",.look,.light,.ru), ("compactPlayer",.player,.dark,.ru),
        ("largeText",nil,.dark,.en), ("largeDownloads",.media,.light,.ru),
        ("largeOverlays",.overlays,.dark,.ru), ("largePlayer",.player,.dark,.en),
        ("largeConfirmation",.confirm,.light,.ru), ("emptyHistory",.inbox,.dark,.ru),
        ("search",nil,.light,.ru), ("searchEN",nil,.dark,.en),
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
        DispatchQueue.main.asyncAfter(deadline:.now()+1) {
            if ProcessInfo.processInfo.arguments.contains("--ui") {
                guard let window = self.window else { fatalError("Missing simulator window") }
                Task { @MainActor in
                    await NativeChecks.settings(window)
                    self.checkPostControls(in:window)
                    self.advance()
                }
            } else {
                self.exerciseDiagnostics()
            }
        }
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
            LoginAccess.shared.present(over:window)
            precondition(LoginAccess.shared.hasPanel)
            DispatchQueue.main.asyncAfter(deadline:.now()+1) {
                LoginAccess.shared.close()
                precondition(window.isKeyWindow && LoginAccess.shared.attached(to:window))
                journal.begin()
                self.awaitSignals([.mainResponding,.keychainReadback],remaining:60) {
                    Thread.sleep(forTimeInterval:9.5)
                    self.awaitSignals([.mainDelayed,.mainRecovered],remaining:24) {
                        Task { @MainActor in
                            await NativeChecks.writeChat()
                            try! "PASS".write(to:self.directory.appendingPathComponent("recorded.txt"),atomically:true,encoding:.utf8)
                        }
                    }
                }
            }
        } else if ProcessInfo.processInfo.arguments.contains("--recover") {
            journal.snapshotForExport { saved in
                let document = DiagnosticText(saved)
                let export = String(decoding:document.bytes,as:UTF8.self)
                guard !saved.recording, saved.entries.last?.code == .recoveredAfterRelaunch,
                      journal.persisted(saved.entries), export.contains("mainDelayed"),
                      export.contains("keychainReadback"), !export.contains(Bundle.main.bundleIdentifier!),
                      !export.contains("SIMULATOR0"), !export.contains("://"), !export.contains("@")
                else { fatalError("Recovery or private export failed") }
                Task { @MainActor in
                    try! await NativeChecks.verifyChat()
                    let result = "PASS · chat recovery, deletion, suppression of late writes and diagnostic log recovery"
                    try! result.write(to:self.directory.appendingPathComponent("recovered.txt"),atomically:true,encoding:.utf8)
                }
            }
        } else { fatalError("Missing simulator test stage") }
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
    /// Exercise the two recognizers on a real UIKit surface. Check that
    /// scrolling and reuse leave the host's own targets and actions intact.
    private func checkPostControls(in window:UIWindow) {
        let surface = UIView(frame:window.bounds)
        window.addSubview(surface)
        defer { surface.removeFromSuperview() }
        let pan = UIPanGestureRecognizer()
        surface.addGestureRecognizer(pan)
        let share = UIButton(type:.custom)
        share.frame = CGRect(x:20,y:90,width:44,height:44)
        share.accessibilityLabel = "Поделиться"
        share.isAccessibilityElement = true
        surface.addSubview(share)
        precondition(PostActionTrigger.accessibleControl(in:surface) === share)
        let untitled = PostActionTrigger(in:surface,button:nil,open:{})
        precondition(untitled.isAttached(to:surface) && !surface.isAccessibilityElement)
        let double = surface.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }.first
        precondition(double?.numberOfTouchesRequired == 2 && double?.cancelsTouchesInView == false)
        untitled.detach()
        precondition(!untitled.isAttached(to:surface) && pan.view === surface)
        let button = Control(type:.custom)
        let prior = UIAccessibilityCustomAction(name:"Local") { _ in true }
        button.accessibilityCustomActions = [prior]
        PostTools.style(button,symbol:"arrow.down.to.line",points:24)
        surface.addSubview(button)
        let trigger = PostActionTrigger(in:surface,button:button,open:{})
        precondition(button.image(for:.normal) != nil)
        let hold = button.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first
        precondition(hold?.cancelsTouchesInView == true)
        precondition(button.accessibilityCustomActions?.count == 2)
        precondition(Host.instance.centered(surface))
        surface.frame.origin.y = window.bounds.height*0.75
        precondition(surface.displayed && !Host.instance.centered(surface))
        trigger.detach()
        precondition(button.accessibilityCustomActions?.count == 1 && button.accessibilityCustomActions?.first === prior)
        precondition(pan.view === surface && hold?.view == nil)
    }

    private func render(_ visible:UIView,_ file:String) {
        var rendered = false
        let image = UIGraphicsImageRenderer(bounds:visible.bounds).image { _ in
            rendered = visible.drawHierarchy(in:visible.bounds,afterScreenUpdates:true)
        }
        guard rendered, let data = image.pngData(), data.count > 15000 else { fatalError("Render failed") }
        try! data.write(to:directory.appendingPathComponent(file+".png"),options:.atomic)
    }

    /// Drive the shipping action list, then select 1.5x in its real speed
    /// submenu. Use our settings controller for presentation in Simulator.
    /// No TikTok UI, accounts or remote content are required.
    private func postActions(_ file:String,in window:UIWindow) async {
        guard let parent = window.rootViewController else { fatalError("No presenter") }
        try? await Task.sleep(nanoseconds:500_000_000)
        let make:Media.Action = { [weak parent] title,icon,work in
            UIAction(title:title,image:UIImage(systemName:icon)) { [weak parent] _ in
                if let parent { work(parent,parent.view) }
            }
        }
        let items = PostTools.viewingActions(hasVideo:true,focused:false,toggle:{ _,_ in PostTools.focus.toggle() },make)
        guard let sheet = PostActionSheet.controller(items,stillCurrent:{ [weak parent] in
            parent?.viewIfLoaded?.window === window
        }) as? UINavigationController else { fatalError("No action list") }
        await withCheckedContinuation { (done:CheckedContinuation<Void,Never>) in
            parent.present(sheet,animated:false) { done.resume() }
        }
        func list(at depth:Int) async -> UITableViewController {
            for _ in 0..<75 {
                if sheet.transitionCoordinator == nil, sheet.viewControllers.count == depth,
                   let controller = sheet.topViewController as? UITableViewController,
                   controller.viewIfLoaded?.window === window {
                    controller.tableView.layoutIfNeeded()
                    return controller
                }
                try? await Task.sleep(nanoseconds:60_000_000)
            }
            fatalError("Post menu failed to reach the expected page")
        }
        let root = await list(at:1)
        precondition(root.tableView.numberOfRows(inSection:0) == 3)
        if file == "postActions" {
            try? await Task.sleep(nanoseconds:600_000_000)
            render(window,file)
            await withCheckedContinuation { (done:CheckedContinuation<Void,Never>) in
                sheet.dismiss(animated:false) { done.resume() }
            }
            return
        }
        root.tableView(root.tableView,didSelectRowAt:IndexPath(row:0,section:0))
        let submenu = await list(at:2)
        precondition(submenu.tableView.numberOfRows(inSection:0) == PostTools.speeds.count)
        try? await Task.sleep(nanoseconds:650_000_000)
        render(window,file)
        let pick = IndexPath(row:PostTools.speeds.firstIndex(of:1.5)!,section:0)
        submenu.tableView(submenu.tableView,didSelectRowAt:pick)
        for _ in 0..<75 {
            if parent.presentedViewController == nil && Model.shared.config.speed == 1.5 { return }
            try? await Task.sleep(nanoseconds:60_000_000)
        }
        fatalError("The speed action did not run after dismissal")
    }

    // Do not replace UIWindow.rootViewController from inside a render or
    // dismissal callback. Let the previous screen's transition and toast
    // finish before installing the next genuine view hierarchy.
    private func advance(remaining:Int = 100) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) {
            guard let window = self.window else { return }
            if window.rootViewController?.transitionCoordinator != nil ||
                window.subviews.contains(where:{ $0 is Notice }) {
                guard remaining > 0 else { fatalError("Previous UI did not settle") }
                self.advance(remaining:remaining-1)
            } else { self.next() }
        }
    }

    private func next() {
        guard let window else { return }
        guard !pages.isEmpty else {
            let path = directory.appendingPathComponent("result.txt")
            Model.shared.config = Settings()
            Task.detached(priority:.userInitiated) {
                let result = LocalKeychain.check()
                let status: String
                let photos = ProcessInfo.processInfo.arguments.contains("--write-photos")
                do {
                    try await ExportChecks.media(writePhotos:photos)
                    guard case .success(privateGroup:true,prefixChanged:false) = result else { throw JTError.unavailable }
                    status = "PASS"
                } catch {
                    let fail = "FAIL · media or simulator checks failed · \(error)"
                    try? fail.write(to:path,atomically:true,encoding:.utf8)
                    return
                }
                let report = "\(status) · settings row, RU/EN search, built-in saving, moved pins and private export\n\(status) · comment backdrops, post actions, submenu and speed selection\n\(status) · portrait and landscape exports, no upscaling, missing audio, preview rejection and M4A\nSimulator Keychain · \(result)"
                let saved = photos ? "\nPASS · Photos add-only, ordered pair of images, original and resized video, stale post rejection":""
                try? (report + saved).write(to:path,atomically:true,encoding:.utf8)
            }
            return
        }
        let (file,page,theme,language) = pages.removeFirst()
        var config = Settings()
        config.language = language
        if page == .look || page == .avatars || page == .dock {
            config.mine = .cookie; config.others = .soft; config[.dock] = true; config[.glass] = true
            config[.tabIndicator] = true; config[.tabHaptics] = true; config.tabIcons = .outline
        }
        if page == .privacy { config[.ghost] = true; config[.active] = true; config[.profiles] = true; config[.posts] = true }
        if page == .feed { config[.reposts] = true; config[.ads] = true }
        if page == .inbox { config[.keepText] = true; config[.exactTime] = true }
        if page == .links { config[.date] = true; config[.links] = true; config[.copyCaption] = true }
        if page == .overlays { config[.likeCount] = true; config[.hideLocation] = true }
        if file == "pinned" {
            config.pinned = [.ads,.focusMode,.likeVideo]
            config[.ads] = true; config[.focusMode] = true
        }
        if page == .confirm { config[.likeVideo] = true; config[.follow] = true; config[.comment] = true }
        if page == .discussion { config[.blockMedia] = true; config[.copyText] = true }
        if file == "commentBackground" || file.hasSuffix("Comments") { config.opacity = 0.4 }
        if file == "commentBackgroundEN" { config.opacity = 0 }
        if file == "postActions" || file == "postRates" { config[.focusMode] = true }
        if page == .media {
            switch file {
            case "firstDownload","firstDownloadEN": break
            case "quickDownload": config.saveTo = .files; config.videoSize = .hd720; config[.toolsOnLeft] = true
            case "audioOnly": config[.saveAudio] = true
            default:
                config[.saveAudio] = true; config[.saveImages] = true
            }
        }
        if page == .player { config.speed = 1.25; config[.speedMenu] = true; config[.progress] = true }
        Model.shared.config = config
        window.overrideUserInterfaceStyle = theme
        let target = ["avatars":"shape","tabs":"tabOrder","toolPosition":"videoButton",
                      "commentBackground":"opacity","commentBackgroundEN":"opacity"][file]
        var surface: UIView = window
        if file.hasPrefix("compact") || file.hasPrefix("large") {
            // Same shipping settings hierarchy, hosted at a compact width or
            // an accessibility content size category. No scaled screenshots.
            let compact = file.hasPrefix("compact")
            let frame = compact ? CGRect(x:0,y:0,width:320,height:568):window.bounds
            let container = UIViewController()
            window.rootViewController = container
            let hosting = UIHostingController(rootView:Root(page:page).overlay {
                if file == "largeConfirmation" {
                    ConfirmationPanel(flag:.comment,creator:nil,decide:{ _ in })
                }
            })
            container.addChild(hosting)
            if !compact {
                if #available(iOS 17,*) {
                    hosting.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
                } else {
                    container.setOverrideTraitCollection(UITraitCollection(preferredContentSizeCategory:.accessibilityLarge),forChild:hosting)
                }
            }
            hosting.view.frame = frame
            container.view.addSubview(hosting.view)
            hosting.didMove(toParent:container)
            surface = hosting.view
        } else if file == "emptyHistory" {
            window.rootViewController = UIHostingController(rootView:
                ChatHistory(entries:[],focus:nil,onClose:{},onClear:{}))
        } else if file.hasPrefix("search") {
            window.rootViewController = UIHostingController(rootView:Root(initialQuery:language == .ru ? "без водяного знака":"read"))
        } else if file == "confirmation" || file == "confirmationEN" {
            window.rootViewController = UIHostingController(rootView:
                Root(page:.confirm).overlay(ConfirmationPanel(flag:.follow,creator:nil,decide:{ _ in })))
        } else if file.hasPrefix("installation") {
            window.rootViewController = UIHostingController(rootView:NavigationView {
                Installation().navigationBarTitleDisplayMode(.inline)
            }.navigationViewStyle(.stack))
        } else {
            window.rootViewController = UIHostingController(rootView:Root(page:page).environment(\.settingsTarget,target))
        }
        if !window.isKeyWindow { window.makeKeyAndVisible() }
        if file == "postActions" || file == "postRates" {
            Task { @MainActor in
                await self.postActions(file,in:window)
                self.advance()
            }
            return
        }
        let visible = surface
        DispatchQueue.main.asyncAfter(deadline:.now()+(target != nil ? 2.8:1.10)) {
            window.layoutIfNeeded()
            if file.hasPrefix("compact") { precondition(visible.bounds.width == 320) }
            if file.hasPrefix("large") { precondition(visible.traitCollection.preferredContentSizeCategory.isAccessibilityCategory) }
            self.render(visible,file)
            self.advance()
        }
    }
}
