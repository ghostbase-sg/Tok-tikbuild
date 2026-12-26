import UIKit

@main
final class App: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        var config = Settings()
        config.language = .ru
        config[.ads] = true
        config[.likeVideo] = true
        config[.noDouble] = true
        config[.noRefresh] = true
        config[.oled] = true
        config.others = .cookie
        UserDefaults.standard.set(try! config.encode(),forKey:"sg.ghostbase.JerkTok.v1")
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name:nil,sessionRole:session.role)
        config.delegateClass = Scene.self
        return config
    }
}

final class Fixture: UITableViewController {
    let avatar = UIImageView(image:UIImage(systemName:"person.fill"))
    let like = UIButton(type:.system)
    let tap = UITapGestureRecognizer()
    var likes = 0
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.isPagingEnabled = true
        tableView.refreshControl = UIRefreshControl()
        tableView.separatorStyle = .none
        tableView.rowHeight = UIScreen.main.bounds.height*0.8
    }
    override func tableView(_ tableView: UITableView,numberOfRowsInSection section: Int) -> Int { 1 }
    override func tableView(_ tableView: UITableView,cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style:.default,reuseIdentifier:nil)
        tap.numberOfTapsRequired = 2
        cell.addGestureRecognizer(tap)
        avatar.accessibilityLabel = "Profile picture of @example"
        avatar.frame = CGRect(x:25,y:110,width:60,height:60)
        cell.contentView.addSubview(avatar)
        let ad = UILabel(frame:CGRect(x:30,y:20,width:160,height:52))
        ad.text = "Sponsored"
        cell.contentView.addSubview(ad)
        for (i,b) in [like, UIButton(type:.system)].enumerated() {
            b.frame = CGRect(x:50+120*i,y:200,width:100,height:44)
            b.setTitle(i == 0 ? "Like":"Comments",for:.normal)
            b.isAccessibilityElement = true
            b.addAction(UIAction { [weak self] _ in self?.likes += 1 },for:.touchUpInside)
            cell.contentView.addSubview(b)
        }
        return cell
    }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    let fixture = Fixture()
    private var directory: URL { FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0] }
    private func result(_ line: String) {
        try? line.write(to:directory.appendingPathComponent("result.txt"),atomically:true,encoding:.utf8)
    }
    func scene(_ scene: UIScene,willConnectTo session: UISceneSession,options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene:scene)
        window = win
        win.rootViewController = fixture
        win.makeKeyAndVisible()
        win.overrideUserInterfaceStyle = .light
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { self.verify() }
    }
    func verify() {
        guard let window, window.gestureRecognizers?.compactMap({ $0 as? UILongPressGestureRecognizer })
                .filter({ $0.numberOfTouchesRequired == 2 }).count == 1 else { result("FAIL entry gesture"); return }
        guard !fixture.tap.isEnabled else { result("FAIL double tap"); return }
        guard fixture.tableView.refreshControl == nil else { result("FAIL refresh"); return }
        guard fixture.avatar.layer.mask is CAShapeLayer else { result("FAIL avatar"); return }
        guard fixture.like.subviews.contains(where:{ $0 is UIButton }), fixture.likes == 0 else { result("FAIL guard"); return }
        guard let cell = fixture.tableView.visibleCells.first,
              cell.subviews.contains(where:{ $0.subviews.contains(where:{ $0 is UIButton && ($0 as? UIButton)?.configuration?.image != nil }) }) else {
            result("FAIL feed cover"); return
        }
        JerkTokPresent()
        JerkTokPresent()
        DispatchQueue.main.asyncAfter(deadline:.now()+1.4) {
            guard self.fixture.presentedViewController != nil else { self.result("FAIL presentation"); return }
            self.capture(window,name:"light")
            window.overrideUserInterfaceStyle = .dark
            DispatchQueue.main.asyncAfter(deadline:.now()+0.9) {
                self.capture(window,name:"dark")
                self.fixture.dismiss(animated:false) {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                        JerkTokPresent()
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.9) {
                            self.result(self.fixture.presentedViewController == nil ? "FAIL reopening":"PASS entry, feed, avatar, controls, presentation and reopening")
                        }
                    }
                }
            }
        }
    }
    func capture(_ win: UIWindow,name: String) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds:win.bounds,format:format).image { _ in
            win.drawHierarchy(in:win.bounds,afterScreenUpdates:true)
        }
        try? image.pngData()?.write(to:directory.appendingPathComponent(name+".png"))
    }
}
