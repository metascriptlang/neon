#if !os(macOS)
import SwiftUI

#if os(iOS)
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

	override func viewDidLoad() {
		super.viewDidLoad()
		Self.shown = self
		view.backgroundColor = .black
	}
	override var preferredStatusBarStyle: UIStatusBarStyle { Self.style }
	override var prefersStatusBarHidden: Bool { Self.hidesBar }
}
#else
struct NeonApp: App {
	var body: some Scene { WindowGroup { NeonWindow().modifier(Dialogs()).modifier(Senses()).modifier(Life()) } }
}
@_cdecl("neonRun") func neonRun() { MainActor.assumeIsolated { NeonApp.main() } }

// What the system tells the app of its state and its links.
struct Life: ViewModifier {
	@Environment(\.scenePhase) private var phase
	func body(content: Content) -> some View {
		content
			.onChange(of: phase) {
				if phase == .active { desk.shown = true }
				desk.phase = phase == .active ? "active" : phase == .inactive ? "inactive" : "background"
				neonAppEvent(0, desk.phase)
			}
			.onOpenURL { url in
				if !desk.shown { desk.launchedBy = url.absoluteString }
				neonAppEvent(4, url.absoluteString)
			}
	}
}
#endif

// The program's root, once the window has a size.
private(set) var stage: Model?

// The program's window. It fills the screen and tells the program what the system covers of it.
struct NeonWindow: View {
	@State private var root = stage
	@Environment(\.colorScheme) private var scheme
	@Environment(\.displayScale) private var pixels
	@Environment(\.dynamicTypeSize) private var letters

	var body: some View {
		ZStack(alignment: .topLeading) {
			if let root {
				Plane(model: root)
				#if os(iOS)
				TouchWatch(root: root).frame(width: 0, height: 0)
				#endif
			}
		}
			.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
			.background(.black)
			.environment(\.layoutDirection, .leftToRight) // Yoga has mirrored already
			.ignoresSafeArea()
			// Outside ignoresSafeArea, inside which every inset reads as zero.
			.background { GeometryReader { screen in Color.clear.onAppear { show(screen) }.onChange(of: Shape(screen)) { show(screen) } }.ignoresSafeArea(.keyboard) }
			#if os(watchOS)
			.background { FrameClock() }
			#endif
			.onChange(of: scheme) { neonScheme(scheme == .dark ? 1 : 0) }
			#if os(iOS)
			.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
				guard let window = NeonController.shown?.view.window, let keys = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
				let covered = window.bounds.intersection(window.convert(keys, from: window.screen.coordinateSpace))
				neonKeyboard(covered.isNull ? 0 : Float(covered.height))
			}
			#endif
	}

	private struct Shape: Equatable {
		let size: CGSize, insets: EdgeInsets
		init(_ screen: GeometryProxy) { (size, insets) = (screen.size, screen.safeAreaInsets) }
	}

	private func show(_ screen: GeometryProxy) {
		let edges = screen.safeAreaInsets
		let size = CGSize(width: screen.size.width + edges.leading + edges.trailing, height: screen.size.height + edges.top + edges.bottom)
		#if os(watchOS)
		(desk.pixels, desk.letters, desk.screen) = (Double(pixels), letters.scale, size)
		#endif
		neonScheme(scheme == .dark ? 1 : 0)
		neonSafeArea(Float(edges.top), Float(edges.trailing), Float(edges.bottom), Float(edges.leading))
		if let root {
			root.frame.size = size
			root.placed &+= 1
			return neonResize(Float(size.width), Float(size.height))
		}
		let made = Model(.view)
		made.frame.size = size
		made.isRoot = true
		neonMount(Unmanaged.passRetained(made).toOpaque(), Float(size.width), Float(size.height))
		(root, stage) = (made, made)
	}
}

// Ticks only while the program waits for a frame.
#if os(iOS)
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
#else
@Observable final class FrameRequest { var wanted = false }
let frames = FrameRequest()
@_cdecl("niRequestFrame") func niRequestFrame() -> Int32 {
	if !frames.wanted { frames.wanted = true }
	return 1
}

struct FrameClock: View {
	var body: some View {
		TimelineView(.animation(paused: !frames.wanted)) { time in
			Color.clear.onChange(of: time.date) {
				guard frames.wanted else { return }
				frames.wanted = false
				neonFrame(time.date.timeIntervalSinceNow * 1000)
			}
		}
	}
}
#endif
#endif
