#if os(watchOS)
import SwiftUI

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
