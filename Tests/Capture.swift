// Only built for Simulator. Render the shipping views, with no imitation host UI or account data.
import UIKit
import SwiftUI
import SafariServices
import WebKit
import AuthenticationServices

private final class EmbeddedPage: WKWebView {}
// An empty UIKit view exercises the runtime name boundary in the test
// process. No implementation, content or resources from the host are used.
@objc(TUXCenterToast) private final class MessageBoundary: UIView {}

@main
final class Capture: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name:nil,sessionRole:session.role)
        config.delegateClass = Scene.self
        return config
    }
}
final class Scene: UIResponder, UIWindowSceneDelegate, ASWebAuthenticationPresentationContextProviding,
                   SFSafariViewControllerDelegate {
    var window: UIWindow?
    private var initialPageLoaded: Bool?
    func safariViewController(_ controller:SFSafariViewController, didCompleteInitialLoad success: Bool) {
        initialPageLoaded = success
        fputs("System Safari initial load finished, success=\(success)\n",stderr)
    }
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
        fputs("Simulator scene active\n", stderr)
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
        precondition(LoginScene.readCount == 0 && !LoginRecovery.shared.watching &&
                     !GoogleProfile.shared.monitoring, "Idle launch started sign-in monitoring")
        if ProcessInfo.processInfo.arguments.contains("--routing") {
            Task { @MainActor in
                await self.exerciseWebSession(in:window)
                try! "PASS".write(to:self.directory.appendingPathComponent("returned.txt"),
                                  atomically:true,encoding:.utf8)
            }
            return
        }
        let journal = LoginJournal.shared
        if ProcessInfo.processInfo.arguments.contains("--record") {
            checkSaveControl()
            let old = LoginJournal.Snapshot(entries:[.init(seconds:0,code:.start,value:nil)])
            precondition(old.text.hasPrefix("JerkTok 1.0.0 (4)"))
            exerciseSystemSheets(in:window) {
                self.exerciseFocus(in:window) {
                    journal.begin()
                    self.awaitSignals([.mainResponding,.keychainReadback,.keychainAfterFirstUnlockDeviceOnly],remaining:60) {
                        Thread.sleep(forTimeInterval:9.5)
                        self.awaitSignals([.mainDelayed,.mainRecovered],remaining:24) {
                            self.exerciseGoogleTransport(in:window)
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
                      export.contains("keychainReadback"), export.contains("waitProlonged"),
                      export.contains("spinnerReplaced"), export.contains("spinnerGone"),
                      export.hasPrefix("JerkTok 1.0.0 (5)"), !export.contains(Bundle.main.bundleIdentifier!),
                      !export.contains("SIMULATOR0"), !export.contains("://"), !export.contains("@"),
                      export.contains("googleProfileHTTP403"), export.contains("googleProfileRetry"),
                      !export.contains("fixture.invalid"), !export.contains("GIDSignIn:")
                else { fatalError("Recovery or private export failed") }
                self.exerciseReturn(in:window)
            }
        } else {
            fatalError("Unexpected launch of a second process")
        }
    }

    // A provider can present in the same window. No key-window notification is
    // required in that case. Use UIKit's real alert, Safari and WebKit surfaces.
    private func exerciseSystemSheets(in window: UIWindow, then completion: @escaping () -> Void) {
        guard let root = window.rootViewController else { fatalError("Missing presenter") }
        let access = LoginAccess.shared
        Task { @MainActor in
            var failures = [String]()
            func settle() async { try? await Task.sleep(nanoseconds:700_000_000) }
            @MainActor func check(_ label: String) {
                if access.hasPanel { failures.append(label) }
                access.close()
            }
            let alert = UIAlertController(title:"Error",message:nil,preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"OK",style:.default))
            access.present(over:window)
            await settle()
            precondition(access.panelIsVisible(over:window))
            root.present(alert,animated:false,completion:nil)
            await settle()
            precondition(root.presentedViewController === alert && window.isKeyWindow)
            check("existing panel covered alert")
            await settle()
            access.present(over:window)
            await settle()
            check("new panel covered alert")
            precondition(root.presentedViewController === alert)
            alert.dismiss(animated:false,completion:nil)
            await settle()

            // Loopback only. No account, external provider or remote page.
            let safari = SFSafariViewController(url:self.loopback("page"))
            self.initialPageLoaded = nil
            safari.delegate = self
            access.present(over:window)
            root.present(safari,animated:false,completion:nil)
            await settle()
            precondition(root.presentedViewController === safari)
            check("pending panel covered Safari")
            await settle()
            access.present(over:window)
            await settle()
            check("new panel covered Safari")
            precondition(root.presentedViewController === safari)
            // A presentable controller does not mean Safari finished starting.
            // Never abort the initial load and race another browser session.
            for _ in 0..<300 {
                if self.initialPageLoaded != nil { break }
                try? await Task.sleep(nanoseconds:150_000_000)
            }
            precondition(self.initialPageLoaded == true,"Safari did not load the loopback page")
            await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
                safari.dismiss(animated:false) { done.resume() }
            }
            await settle()
            precondition(root.presentedViewController == nil && window.isKeyWindow)

            let page = EmbeddedPage(frame:root.view.bounds,configuration:WKWebViewConfiguration())
            // A provider can unhide an existing WKWebView without presenting
            // a new controller. The JerkTok panel must give up hit testing.
            page.isHidden = true
            root.view.addSubview(page)
            access.present(over:window)
            await settle()
            precondition(access.panelIsVisible(over:window))
            page.isHidden = false
            await settle()
            precondition(page.displayed && window.isKeyWindow && root.presentedViewController == nil)
            check("existing panel covered embedded browser")
            if LoginScene.read(window)?.screen != .screenWeb { failures.append("embedded browser missed") }
            access.present(over:window)
            await settle()
            check("new panel covered embedded browser")
            page.removeFromSuperview()
            await settle()
            access.present(over:window)
            await settle()
            precondition(access.panelIsVisible(over:window), "Menu unavailable after WebKit left")
            access.close()
            await settle()
            precondition(failures.isEmpty,"Same-window handoff: " + failures.joined(separator:", "))
            await self.exerciseEntryHandoff(in:window)
            await self.exerciseWebSession(in:window)
            completion()
        }
    }

    // Let UIKit actually move focus without typing, supplying or simulating a code.
    // Exercise both an in-place form change and a reused navigation controller.
    @MainActor private func exerciseEntryHandoff(in window: UIWindow) async {
        guard let original = window.rootViewController else { fatalError("Missing presenter") }
        let access = LoginAccess.shared
        let form = UIViewController()
        let nav = UINavigationController(rootViewController:form)
        func settle() async { try? await Task.sleep(nanoseconds:750_000_000) }
        window.rootViewController = nav
        await settle()
        let field = UITextField(frame:CGRect(x:24,y:160,width:180,height:44))
        field.textContentType = .telephoneNumber
        form.view.addSubview(field)
        // A stock form may end editing before sending. With no opt-in there
        // must be no view walk, provider listener or timer at that point.
        let beforeEditing = LoginScene.readCount
        precondition(field.becomeFirstResponder())
        await settle()
        precondition(field.resignFirstResponder())
        await settle()
        precondition(beforeEditing == LoginScene.readCount && !LoginRecovery.shared.watching &&
                     !GoogleProfile.shared.monitoring && !access.hasPanel)
        // Stop an automatic check while it is still pending. Explicit
        // monitoring belongs to the user and survives a preference change.
        Model.shared.config[.monitorLogin] = true
        precondition(GoogleProfile.shared.monitoring)
        Model.shared.config[.monitorLogin] = false
        await settle()
        precondition(beforeEditing == LoginScene.readCount && !GoogleProfile.shared.monitoring)
        LoginRecovery.shared.watch(window,explicit:true)
        Model.shared.config[.monitorLogin] = true
        Model.shared.config[.monitorLogin] = false
        precondition(LoginRecovery.shared.watching && GoogleProfile.shared.monitoring)
        LoginRecovery.shared.stop()
        precondition(!LoginRecovery.shared.watching && !GoogleProfile.shared.monitoring)
        fputs("UIKit focus: phone field resigned without idle monitoring. Manual monitor detached on stop.\n",stderr)

        // A result can arrive on the current form, with no controller or
        // key-window change. Keep UIKit in control across all three edges.
        let spinner = UIActivityIndicatorView(style:.large)
        spinner.frame = CGRect(x:24,y:240,width:44,height:44)
        spinner.hidesWhenStopped = false
        form.view.addSubview(spinner)
        access.present(over:window)
        spinner.startAnimating()
        await settle()
        precondition(!access.hasPanel && window.isKeyWindow)
        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        spinner.stopAnimating()
        await settle()
        precondition(!access.hasPanel && nav.visibleViewController === form && window.isKeyWindow,
                     "Panel covered a result on the same form")
        spinner.startAnimating()
        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        let nextIndicator = UIActivityIndicatorView(style:.large)
        nextIndicator.frame = spinner.frame
        form.view.addSubview(nextIndicator)
        nextIndicator.startAnimating()
        spinner.removeFromSuperview()
        await settle()
        precondition(!access.hasPanel && nav.visibleViewController === form && nextIndicator.isAnimating)
        nextIndicator.removeFromSuperview()
        precondition(!LoginRecovery.shared.watching && !GoogleProfile.shared.monitoring)
        fputs("UIKit: panel yielded to progress start, completion and replacement on the same form.\n",stderr)
        // Some responses appear in place without any change to the spinner.
        let feedback = MessageBoundary(frame:CGRect(x:24,y:240,width:180,height:44))
        feedback.isHidden = true
        window.addSubview(feedback)
        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        feedback.isHidden = false
        await settle()
        precondition(LoginScene.read(window)?.screen == .screenMessage && !access.hasPanel)
        access.present(over:window)
        precondition(!access.hasPanel && feedback.displayed && window.isKeyWindow)
        feedback.removeFromSuperview()
        fputs("UIKit: visible message took priority with no form or indicator change.\n",stderr)
        field.textContentType = .emailAddress
        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        precondition(field.becomeFirstResponder())
        await settle()
        precondition(field.isFirstResponder && window.isKeyWindow && !access.hasPanel)
        access.present(over:window)
        precondition(!access.hasPanel && field.isFirstResponder)
        precondition(field.resignFirstResponder())
        await settle()
        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        field.textContentType = .oneTimeCode
        await settle()
        precondition(LoginScene.read(window)?.screen == .screenVerification)
        precondition(!access.hasPanel && !access.canReturn(in:window))
        precondition(access.sample(offline:false)?.loading == nil)
        // An intentional export is possible after editing stops, even if a
        // code field is still visible. Focus must immediately remove it.
        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        precondition(field.becomeFirstResponder())
        await settle()
        precondition(field.isFirstResponder && window.isKeyWindow && !access.hasPanel)
        access.present(over:window)
        precondition(!access.hasPanel && field.isFirstResponder)
        precondition(field.resignFirstResponder())
        field.removeFromSuperview()
        await settle()

        access.present(over:window)
        await settle()
        precondition(access.panelIsVisible(over:window))
        let next = UIViewController()
        nav.pushViewController(next,animated:false)
        await settle()
        precondition(!access.hasPanel && nav.visibleViewController === next && window.isKeyWindow)
        window.rootViewController = original
        await settle()
        precondition(LoginScene.read(window)?.allowsPanel == true)
        fputs("UIKit focus and code entry preserved across menu and navigation changes\n",stderr)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let window else { fatalError("Missing web authentication anchor") }
        fputs("System presentation anchor requested, key=\(window.isKeyWindow)\n",stderr)
        return window
    }

    private func loopback(_ path: String) -> URL {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of:"--port"), index+1 < args.count,
              let port = UInt16(args[index+1]),
              let url = URL(string:"http://127.0.0.1:\(port)/\(path)") else { fatalError("Loopback missing") }
        return url
    }

    // Exercise iOS routing only. The simulator app owns both the scheme and
    // the local redirect. This sends no requests to Google or TikTok.
    @MainActor private func exerciseWebSession(in window: UIWindow) async {
        let before = LoginScene.readCount
        precondition(!GoogleProfile.shared.monitoring && !LoginRecovery.shared.watching)
        guard let root = window.rootViewController else { fatalError("Lost application root") }
        @MainActor func hostVisible() -> Bool {
            window.isKeyWindow && window.windowScene?.activationState == .foregroundActive &&
                window.rootViewController === root && root.presentedViewController == nil &&
                root.transitionCoordinator == nil && root.viewIfLoaded?.window === window &&
                root.viewIfLoaded?.displayed == true
        }
        for _ in 0..<100 {
            if hostVisible() { break }
            try? await Task.sleep(nanoseconds:100_000_000)
        }
        precondition(hostVisible(),"Initiating controller not ready for web authentication")
        // A cold browser can spend the full callback budget before even
        // reaching the local server. Measure both stages independently for
        // each system session, with a different marker per app and API.
        @MainActor func verifyDelivery(_ label: String, stamp: URL, startedAt: TimeInterval,
                                      uptime: TimeInterval, arrival: () -> TimeInterval?) async {
            #if arch(x86_64)
            let startupLimit: TimeInterval = 90
            #else
            let startupLimit: TimeInterval = 24
            #endif
            let deliveryLimit: TimeInterval = 24
            var servedAt: TimeInterval?
            while ProcessInfo.processInfo.systemUptime-uptime < startupLimit + deliveryLimit {
                try? await Task.sleep(nanoseconds:200_000_000)
                if servedAt == nil, let text = try? String(contentsOf:stamp,encoding:.utf8) {
                    servedAt = TimeInterval(text)
                }
                if arrival() != nil { break }
                if let servedAt {
                    if Date().timeIntervalSince1970-servedAt > deliveryLimit { break }
                } else if ProcessInfo.processInfo.systemUptime-uptime >= startupLimit { break }
            }
            let ms = Int((ProcessInfo.processInfo.systemUptime-uptime)*1000)
            fputs("\(label) elapsedMs=\(ms) served=\(servedAt != nil) received=\(arrival() != nil) visible=\(hostVisible())\n",stderr)
            guard let servedAt else { fatalError("\(label): no redirect issued by the local server") }
            guard let receivedAt = arrival() else { fatalError("\(label): no callback after local redirect") }
            let startup = servedAt-startedAt
            let callback = receivedAt-servedAt
            fputs("\(label) browserStartupMs=\(Int(startup*1000)) deliveryMs=\(Int(callback*1000))\n",stderr)
            precondition((0...startupLimit).contains(startup) && (0...deliveryLimit).contains(callback),
                         "\(label): browser startup or callback missed its deadline")
        }
        // Both completions can precede dismissal of the system sheet.
        @MainActor func waitForPresenter() async {
            for _ in 0..<100 {
                if hostVisible() {
                    try? await Task.sleep(nanoseconds:100_000_000)
                    if hostVisible() { return }
                }
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            fatalError("Callback arrived but UIKit did not restore the initiating controller")
        }
        let copy = ProcessInfo.processInfo.arguments.contains("--routing") ? "peer" : "first"
        let url = loopback("return/"+copy)
        let stamp = directory.appendingPathComponent("redirect-time")
        let appAuthStamp = directory.appendingPathComponent("appauth-redirect-time")
        precondition(!FileManager.default.fileExists(atPath:stamp.path))
        precondition(!FileManager.default.fileExists(atPath:appAuthStamp.path))
        let scheme = "sg.ghostbase.jerktokcapture"
        // A path-only callback is different from a URL with an authority.
        // Check the components used for routing after iOS parses the URL.
        let route = scheme + ":/oauth2callback"
        let expected = URL(string:route)!.standardized
        var completions = 0
        var returned = false
        var receivedAt: TimeInterval?
        let session = ASWebAuthenticationSession(url:url,callbackURLScheme:scheme) { target,error in
            let arrival = Date().timeIntervalSince1970
            let actual = target?.standardized
            let rawMatches = target?.absoluteString == route + "?test=1"
            let hostMatches = actual?.host == expected.host
            let pathMatches = actual?.path == expected.path && expected.path == "/oauth2callback"
            let queryMatches = target?.query == "test=1"
            let sameScheme = actual?.scheme == expected.scheme
            let success = error == nil && target != nil && queryMatches && sameScheme &&
                hostMatches && pathMatches && actual?.port == expected.port
            let flags = "error=\(error != nil) received=\(target != nil) exact=\(rawMatches) " +
                "scheme=\(sameScheme) host=\(hostMatches) path=\(pathMatches) query=\(queryMatches) " +
                "expectedHostNil=\(expected.host == nil) actualHostNil=\(actual?.host == nil) " +
                "actualHostEmpty=\(actual?.host == "") standardizedChanged=\(expected.absoluteString != route)"
            fputs("Test URL \(flags)\n",stderr)
            DispatchQueue.main.async {
                completions += 1
                returned = success
                receivedAt = arrival
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = true
        precondition(window.isKeyWindow && !LoginAccess.shared.hasPanel)
        let startedAt = Date().timeIntervalSince1970
        let started = ProcessInfo.processInfo.systemUptime
        precondition(session.canStart && session.start(),"System web authentication session refused to start")
        fputs("Started local system session\n", stderr)
        await verifyDelivery("Test URL", stamp:stamp, startedAt:startedAt, uptime:started) { receivedAt }
        withExtendedLifetime(session) {}
        await waitForPresenter()
        precondition(completions == 1,"Duplicate loopback completion")
        precondition(window.isKeyWindow && LoginAccess.shared.currentWindow() === window)
        precondition(!LoginAccess.shared.hasPanel && LoginAccess.shared.attached(to:window))
        // Check actual AppAuth against the same URL shape independently of
        // Swift Foundation's raw string representation. No account is involved.
        var delivered = false
        var responses = 0
        var appAuthArrival: TimeInterval?
        let appAuthStartedAt = Date().timeIntervalSince1970
        let appAuthStarted = ProcessInfo.processInfo.systemUptime
        JTCheckAppAuth(root,loopback("appauth/"+copy)) { accepted in
            if responses == 0 { appAuthArrival = Date().timeIntervalSince1970 }
            responses += 1
            delivered = accepted
        }
        await verifyDelivery("AppAuth fixture",stamp:appAuthStamp,startedAt:appAuthStartedAt,
                             uptime:appAuthStarted) { appAuthArrival }
        await waitForPresenter()
        try? await Task.sleep(nanoseconds:750_000_000)
        precondition(responses == 1 && delivered,"AppAuth 1.7.6 did not deliver the expected test denial once")
        precondition(hostVisible() && !LoginAccess.shared.hasPanel,"AppAuth did not restore its presenter")
        precondition(returned && completions == 1,"System callback changed route or query")
        precondition(before == LoginScene.readCount && !GoogleProfile.shared.monitoring &&
                     !LoginRecovery.shared.watching,"Unrequested monitoring during web authentication")
        fputs("AppAuth fixture: no JerkTok screen reads, timers or Google listeners during handoff\n",stderr)
    }

    // Actual GTMSessionFetcher with controlled HTTP statuses, no OAuth or
    // external traffic. Unrelated requests must never produce an event.
    private func exerciseGoogleTransport(in window: UIWindow) {
        let profile = GoogleProfile.shared
        precondition(profile.monitoring && !LoginRecovery.shared.watching)
        let journal = LoginJournal.shared
        JTCheckGoogleTransport(403,false,false,0) { ignored in
            DispatchQueue.main.asyncAfter(deadline:.now()+1.1) {
                precondition(ignored == 403 && profile.step == nil)
                precondition(!journal.snapshot.entries.contains { $0.code == .googleProfileStarted })
                JTCheckGoogleTransport(403,true,false,0) { failure in
                    precondition(failure == 403)
                    self.awaitSignals([.googleProfileStarted,.googleProfileHTTP403],remaining:10) {
                        precondition(profile.step == .denied(403) && !profile.hasNotice)
                        JTCheckGoogleTransport(200,true,true,0) { recovered in
                            precondition(recovered == 200, "Expected 503 followed by a successful automatic retry")
                            self.awaitSignals([.googleProfileRetry,.googleProfileHTTP2xx],remaining:10) {
                                let codes = journal.snapshot.entries.map(\.code)
                                precondition(codes.filter { $0 == .googleProfileStarted }.count == 2)
                                precondition(!codes.contains(.googleProfileHTTP5xx))
                                precondition(!codes.contains(.googleProfileNoVerdict))
                                precondition(profile.step == nil && !profile.hasNotice && window.isKeyWindow)
                                self.exerciseDelayedProfile(in:window)
                            }
                        }
                    }
                }
            }
        }
    }

    private func exerciseDelayedProfile(in window: UIWindow) {
        let profile = GoogleProfile.shared
        // No visible loading indicator, no recognized sign-in controller.
        // The slow request must be available in the menu without taking focus.
        var observedDelay = false
        JTCheckGoogleTransport(408,true,false,25) { status in
            precondition(observedDelay && status == 408)
            self.awaitSignals([.googleProfileHTTPTimeout],remaining:8) {
                precondition(profile.step == .timedOut && !profile.hasNotice && window.isKeyWindow)
                self.exerciseWait(in:window)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+22) {
            observedDelay = profile.step == .slow && !profile.hasNotice && window.isKeyWindow
        }
    }

    // Exercise an actual UIKit key-window handoff. No provider, network
    // request, credentials or imitation sign-in screen in this test.
    private func exerciseFocus(in window: UIWindow, then completion: @escaping () -> Void) {
        guard let scene = window.windowScene else { fatalError("Scene disconnected") }
        let access = LoginAccess.shared
        access.present(over:window)
        precondition(access.hasPanel && window.isKeyWindow,"Menu unavailable after the initiating screen reappeared")
        DispatchQueue.main.asyncAfter(deadline:.now()+0.7) {
            precondition(access.panelIsVisible(over:window))
            access.close()
            precondition(window.isKeyWindow && !access.hasPanel)
            let other = UIWindow(windowScene:scene)
            other.rootViewController = UIViewController()
            // Handoff in the same event as an immediate reopen.
            access.present(over:window)
            precondition(access.hasPanel && !access.panelIsVisible(over:window))
            other.makeKeyAndVisible()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                precondition(other.isKeyWindow && !window.isKeyWindow && !access.hasPanel)
                access.close()
                access.present(over:window)
                precondition(other.isKeyWindow && !access.hasPanel)
                window.makeKey()
                precondition(access.attached(to:window))
                // Handoff when the menu is already visible.
                access.present(over:window)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.7) {
                    precondition(access.panelIsVisible(over:window))
                    other.makeKey()
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                        precondition(other.isKeyWindow && !access.hasPanel)
                        window.makeKey()
                        other.isHidden = true
                        precondition(window.isKeyWindow && access.attached(to:window))
                        completion()
                    }
                }
            }
        }
    }

    // Exercise both public navigation mechanisms with UIKit screens we own.
    // The test passes exact object identities in place of host-specific names.
    private func exerciseReturn(in window: UIWindow) {
        let start = UIViewController()
        let child = UIViewController()
        let nav = UINavigationController(rootViewController:start)
        window.rootViewController = nav
        nav.pushViewController(child,animated:false)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
            @MainActor func route(_ from: UIViewController,_ to: UIViewController) -> LoginReturn? {
                guard let scene = LoginScene.read(window) else { return nil }
                return LoginReturn.resolve(from:from,in:scene) { $0 === from && $1 === to }
            }
            let wheel = UIActivityIndicatorView(style:.large)
            wheel.frame = CGRect(x:40,y:240,width:44,height:44)
            window.addSubview(wheel)
            wheel.startAnimating()
            precondition(LoginScene.read(window)?.wheel === wheel)
            precondition(route(child,start) == nil && nav.visibleViewController === child,
                         "Navigation offered during a visible wait")
            wheel.stopAnimating()
            wheel.removeFromSuperview()
            precondition(!LoginAccess.shared.canReturn(in:window))
            precondition(route(child,child) == nil)
            child.navigationItem.hidesBackButton = true
            precondition(route(child,start) == nil)
            child.navigationItem.hidesBackButton = false
            precondition(route(child,start)?.perform() == true)
            DispatchQueue.main.asyncAfter(deadline:.now()+1.2) {
                precondition(nav.topViewController === start)
                let sheet = UIViewController()
                sheet.modalPresentationStyle = .pageSheet
                start.present(sheet,animated:false) {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                        sheet.isModalInPresentation = true
                        precondition(route(sheet,start) == nil)
                        sheet.isModalInPresentation = false
                        window.addSubview(wheel)
                        wheel.startAnimating()
                        precondition(LoginScene.read(window)?.wheel === wheel)
                        precondition(route(sheet,start) == nil && start.presentedViewController === sheet)
                        wheel.stopAnimating()
                        wheel.removeFromSuperview()
                        precondition(route(sheet,child) == nil)
                        precondition(route(sheet,start)?.perform() == true)
                        DispatchQueue.main.asyncAfter(deadline:.now()+1.2) {
                            precondition(sheet.presentingViewController == nil && nav.visibleViewController === start)
                            self.next()
                        }
                    }
                }
            }
        }
    }

    // Use real UIKit spinners over our own settings view, with one replacement.
    // Unknown screens must allow only the menu, never navigation or a retry.
    private func exerciseWait(in window: UIWindow) {
        Model.shared.config.language = .ru
        let journal = LoginJournal.shared
        let baseline = journal.snapshot.entries.count
        let first = UIActivityIndicatorView(style:.large)
        first.bounds = CGRect(x:0,y:0,width:40,height:40)
        first.center = CGPoint(x:window.bounds.midX,y:window.bounds.midY)
        window.addSubview(first)
        first.startAnimating()
        window.layoutIfNeeded()
        guard first.isAnimating, first.displayed else { fatalError("UIKit indicator is not on screen") }
        guard LoginScene.read(window)?.wheel === first else { fatalError("Window indicator not recognized") }
        awaitSignals([.spinnerVisible],remaining:20,after:baseline) {
            first.removeFromSuperview()
            let wheel = UIActivityIndicatorView(style:.large)
            wheel.bounds = first.bounds
            wheel.center = first.center
            window.addSubview(wheel)
            let started = ProcessInfo.processInfo.systemUptime
            wheel.startAnimating()
            // Observe the actual card while on screen. Disk events can lag
            // behind UIKit or refer to an earlier indicator during startup.
            Task { @MainActor in
                while !LoginRecovery.shared.visible &&
                        ProcessInfo.processInfo.systemUptime - started < 55 {
                    try? await Task.sleep(nanoseconds:100_000_000)
                }
                precondition(LoginRecovery.shared.visible && wheel.isAnimating && wheel.displayed,
                             "Missing active wait card. " + journal.snapshot.text)
                precondition(ProcessInfo.processInfo.systemUptime - started >= SignInWait.threshold,
                             "Previous indicator's time leaked into the new wait")
                precondition(!LoginAccess.shared.canReturn(in:window))
                guard let card = window.subviews.compactMap({ $0 as? LoginNotice }).first else {
                    fatalError("Wait card missing from host window")
                }
                window.layoutIfNeeded()
                CATransaction.flush()
                // The presentation layer is optional once the animation
                // finishes. Only rely on the model when there are no active
                // animations, the view is laid out and the window owns it.
                @MainActor func cardReady() -> Bool {
                    guard card.window === window, window.isKeyWindow, card.displayed,
                          card.alpha >= 0.99, card.layer.opacity >= 0.99,
                          card.layer.animationKeys()?.isEmpty != false else { return false }
                    return (card.layer.presentation()?.opacity ?? card.layer.opacity) >= 0.99
                }
                var stableSamples = 0
                for _ in 0..<50 {
                    try? await Task.sleep(nanoseconds:50_000_000)
                    stableSamples = cardReady() ? stableSamples + 1 : 0
                    if stableSamples == 2 { break }
                }
                fputs("UIKit: wait card attached=\(card.window === window) visible=\(card.displayed) " +
                      "animations=\(card.layer.animationKeys()?.count ?? 0) model=\(card.layer.opacity) " +
                      "presentation=\(card.layer.presentation()?.opacity ?? -1)\n",stderr)
                precondition(stableSamples == 2 && cardReady() && wheel.isAnimating && wheel.displayed,
                             "Wait card did not settle on the active window")
                let image = UIGraphicsImageRenderer(bounds:window.bounds).image { _ in
                    precondition(window.drawHierarchy(in:window.bounds,afterScreenUpdates:true),
                                 "UIKit could not render the complete wait card")
                }
                try! image.pngData()!.write(to:self.directory.appendingPathComponent("waiting.png"),options:.atomic)
                wheel.stopAnimating()
                try? await Task.sleep(nanoseconds:500_000_000)
                precondition(!LoginRecovery.shared.visible && window.isKeyWindow,
                             "Wait card covered an in-place result")
                self.awaitSignals([.spinnerReplaced,.spinnerOver15s,.waitProlonged,.spinnerGone],
                                  remaining:12,after:baseline) {
                    precondition(!LoginRecovery.shared.visible)
                    precondition(journal.snapshot.entries.dropFirst(baseline).filter { $0.code == .waitProlonged }.count == 1)
                    wheel.removeFromSuperview()
                    try! "PASS".write(to:self.directory.appendingPathComponent("recorded.txt"),atomically:true,encoding:.utf8)
                }
            }
        }
    }

    private func awaitSignals(_ required: [LoginJournal.Signal], remaining: Int, after: Int = 0,
                              ready: @escaping () -> Void) {
        let journal = LoginJournal.shared
        let current = journal.snapshot
        let codes = current.entries.dropFirst(after).map(\.code)
        if current.recording, !current.diskError, required.allSatisfy(codes.contains),
           journal.persisted(current.entries) { ready(); return }
        guard remaining > 0 else { fatalError("Timed out waiting for \(required), got \(current.text)") }
        DispatchQueue.main.asyncAfter(deadline:.now() + .seconds(1)) {
            self.awaitSignals(required,remaining:remaining-1,after:after,ready:ready)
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
                let report = "\(status) · key-window handoff, production settings rendered, spinner change, delay card, cleanup, back and sheet recovery, stall and log recovery after relaunch\nSimulator Keychain · \(result)"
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
