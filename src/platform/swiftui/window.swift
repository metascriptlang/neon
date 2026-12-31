#if !os(macOS)
import SwiftUI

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
#endif
