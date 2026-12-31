#if os(iOS)
import SwiftUI

@_cdecl("neonRun") func neonRun() { _ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(NeonDelegate.self)) }

final class NeonDelegate: UIResponder, UIApplicationDelegate {
	func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
		let scene = UISceneConfiguration(name: nil, sessionRole: session.role)
		scene.delegateClass = NeonScene.self
		return scene
	}
	func applicationWillTerminate(_ app: UIApplication) { neonTerminated() }
}

// An app has one window. The system may drop its scene in the background and connect another later: that one shows the same root.
final class NeonScene: UIResponder, UIWindowSceneDelegate {
	private static weak var held: UIWindowScene?
	var window: UIWindow?

	func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
		guard let scene = scene as? UIWindowScene else { return }
		if let held = Self.held {
			UIApplication.shared.requestSceneSessionActivation(held.session, userActivity: nil, options: nil)
			return UIApplication.shared.requestSceneSessionDestruction(session, options: nil)
		}
		Self.held = scene
		let link = options.urlContexts.first?.url ?? options.userActivities.compactMap(page).first
		if let link { stage == nil ? niLinkingLaunched([UIApplication.LaunchOptionsKey.url: link]) : niLinkingOpened(link) }
		let made = UIWindow(windowScene: scene)
		made.rootViewController = NeonController(rootView: NeonWindow())
		made.makeKeyAndVisible()
		window = made
	}
	func sceneDidDisconnect(_ scene: UIScene) { if Self.held === scene { Self.held = nil } }
	func sceneDidBecomeActive(_ scene: UIScene) { niLinkingActive() }
	func scene(_ scene: UIScene, openURLContexts links: Set<UIOpenURLContext>) { for link in links { niLinkingOpened(link.url) } }
	func scene(_ scene: UIScene, continue activity: NSUserActivity) { if let link = page(activity) { niLinkingOpened(link) } }

	private func page(_ activity: NSUserActivity) -> URL? { activity.activityType == NSUserActivityTypeBrowsingWeb ? activity.webpageURL : nil }
}

final class NeonController: UIHostingController<NeonWindow> {
	static var style = UIStatusBarStyle.default { didSet { shown?.setNeedsStatusBarAppearanceUpdate() } }
	static var hidesBar = false { didSet { shown?.setNeedsStatusBarAppearanceUpdate() } }
	static weak var shown: NeonController?
	// Points it covers of the window; an input may be typed in with no keyboard on the screen.
	static var keyboard: CGFloat = 0

	override func viewDidLoad() {
		super.viewDidLoad()
		Self.shown = self
		view.backgroundColor = .black
	}
	override var preferredStatusBarStyle: UIStatusBarStyle { Self.style }
	override var prefersStatusBarHidden: Bool { Self.hidesBar }
}
// Ticks only while the program waits for a frame.
// src/platform/ios/bridge.m niRequestFrame: a link paused after every frame loses frames, so it first runs idle for a few.
private final class FrameClock: NSObject {
	private var link: CADisplayLink?
	private var wanted = false, idle = 0

	func ask() {
		(wanted, idle) = (true, 0)
		if let link { return link.isPaused = false }
		let link = CADisplayLink(target: self, selector: #selector(tick)), fastest = Float(UIScreen.main.maximumFramesPerSecond)
		link.preferredFrameRateRange = CAFrameRateRange(minimum: fastest, maximum: fastest, preferred: fastest)
		link.add(to: .main, forMode: .common)
		self.link = link
	}
	@objc private func tick(_ link: CADisplayLink) {
		if !wanted {
			idle += 1
			link.isPaused = idle >= 4
			return
		}
		(wanted, idle) = (false, 0)
		neonFrame((link.targetTimestamp - CACurrentMediaTime()) * 1000)
	}
}
private let clock = FrameClock()
@_cdecl("niRequestFrame") func niRequestFrame() -> Int32 {
	clock.ask()
	return 1
}
#endif
