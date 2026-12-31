#if !os(watchOS)
import SwiftUI

// A view of UIKit's or AppKit's that SwiftUI has no equal of (a page, a player, a camera): the older hosts' own class,
// told its props by name, in a node like any other. The node keeps it, so it plays on while SwiftUI takes it on and off.
#if os(macOS)
typealias PlatformView = NSView
typealias PlatformHolder = NSViewRepresentable
#else
typealias PlatformView = UIView
typealias PlatformHolder = UIViewRepresentable
#endif

struct ForeignView: PlatformHolder {
	let view: PlatformView
	#if os(macOS)
	func makeNSView(context: Context) -> NSView { view }
	func updateNSView(_ view: NSView, context: Context) {}
	func sizeThatFits(_ size: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? { size.replacingUnspecifiedDimensions() }
	#else
	func makeUIView(context: Context) -> UIView { view }
	func updateUIView(_ view: UIView, context: Context) {}
	func sizeThatFits(_ size: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? { size.replacingUnspecifiedDimensions() }
	#endif
}

// A SwiftUI of its own that is given its size and paints nothing behind what it holds.
#if os(macOS)
func hosting<Content: View>(_ content: Content) -> NSHostingView<Content> {
	let view = NSHostingView(rootView: content)
	(view.safeAreaRegions, view.sizingOptions) = ([], [])
	return view
}
#else
func hosting<Content: View>(_ content: Content) -> UIHostingController<Content> {
	let controller = UIHostingController(rootView: content)
	controller.safeAreaRegions = []
	controller.view.backgroundColor = .clear
	return controller
}
#endif

#if os(macOS)
@_cdecl("neonCssColor") func neonCssColor(_ css: NSString) -> NSColor? { cssColor(css as String).map(NSColor.init) }
#endif

@_cdecl("neonForeign") func neonForeign(_ view: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
	let m = Model(.foreign)
	m.foreign = Unmanaged<PlatformView>.fromOpaque(view).takeRetainedValue()
	foreigns.append(m)
	return Unmanaged.passRetained(m).toOpaque()
}
@_cdecl("neonForeignView") func neonForeignView(_ node: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
	Unmanaged.passUnretained(model(node).foreign!).toOpaque()
}
#endif
