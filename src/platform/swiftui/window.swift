#if !os(macOS)
import SwiftUI

struct NeonApp: App {
	var body: some Scene { WindowGroup { NeonWindow() } }
}
@_cdecl("neonRun") func neonRun() { MainActor.assumeIsolated { NeonApp.main() } }

// The program's window. It fills the screen and tells the program what the system covers of it.
struct NeonWindow: View {
	@State private var root: Model?
	@Environment(\.colorScheme) private var scheme
	@Environment(\.scenePhase) private var phase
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
			.ignoresSafeArea()
			// Outside ignoresSafeArea, inside which every inset reads as zero.
			.background { GeometryReader { screen in Color.clear.onAppear { show(screen) }.onChange(of: Shape(screen)) { show(screen) } }.ignoresSafeArea(.keyboard) }
			.background { FrameClock() }
			.onChange(of: scheme) { neonScheme(scheme == .dark ? 1 : 0) }
			.onChange(of: phase) {
				if phase == .active { desk.shown = true }
				desk.phase = phase == .active ? "active" : phase == .inactive ? "inactive" : "background"
				neonAppEvent(0, desk.phase)
			}
			.modifier(Dialogs())
			.onOpenURL { url in
				if !desk.shown { desk.launchedBy = url.absoluteString }
				neonAppEvent(4, url.absoluteString)
			}
			#if os(iOS)
			.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
				guard let root, let keys = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
				neonKeyboard(Float(max(0, root.frame.height - keys.minY)))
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
		(desk.pixels, desk.letters, desk.screen) = (Double(pixels), letters.scale, size)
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
		root = made
	}
}

// Ticks only while the program waits for a frame.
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
