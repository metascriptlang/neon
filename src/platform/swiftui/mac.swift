#if os(macOS)
import SwiftUI

// A Neon root in a window of Ion's (src/platform/macos/ion.ms): SwiftUI fills it above Ion's own view. It answers for a
// point only where a Neon node lies, so that a click elsewhere reaches Ion's view and a web view under it.
@objc(NeonSwiftUIRoot) final class RootView: NSHostingView<RootPlane> {
	let model: Model
	// What takes the keys once no input does: Ion's own view.
	weak var resting: NSResponder?
	// Where the program put the screen reader's focus.
	var spoken: Speaker?
	init(_ model: Model, _ frame: CGRect) {
		self.model = model
		super.init(rootView: RootPlane(model: model))
		self.frame = frame
		autoresizingMask = [.width, .height]
		sizingOptions = []
	}
	required init(rootView: RootPlane) { fatalError("neon swiftui host: a root is made with its model") }
	required init?(coder: NSCoder) { nil }

	override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
	override func hitTest(_ point: NSPoint) -> NSView? {
		let local = convert(point, from: superview)
		guard bounds.contains(local), let found = hit(model, local) else { return nil }
		return Mover.view(under: found) ?? super.hitTest(point) ?? self
	}
	func drawnChildren() -> [Any]? { super.accessibilityChildren() }
	override func accessibilityChildren() -> [Any]? { spokenChildren() }
	override func accessibilityHitTest(_ point: NSPoint) -> Any? { spokenAt(point) ?? self }
	override var accessibilityFocusedUIElement: Any? { spoken ?? super.accessibilityFocusedUIElement }
}

struct RootPlane: View {
	let model: Model
	@Environment(\.colorScheme) private var scheme
	var body: some View {
		ZStack(alignment: .topLeading) { Plane(model: model) }
			.filling()
			.environment(\.layoutDirection, .leftToRight) // Yoga has mirrored already
			.onChange(of: scheme) { neonScheme(scheme == .dark ? 1 : 0) }
	}
}

var roots: [RootView] = []
func rootView(of m: Model) -> RootView? { roots.first { m.isIn($0.model) } }
private var pressed: RootView?

// Sees each mouse event before the view it is for, and leaves it to that view.
private let mouse: Any? = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
	let time = event.timestamp * 1000
	if event.type == .leftMouseDown {
		guard let root = roots.first(where: { $0.window === event.window }), root.under(event) else { return event }
		let at = root.place(event)
		tellMoves()
		if touchBegan(root.model, at, time) != nil { pressed = root }
	} else if let root = pressed {
		let at = root.place(event)
		if event.type == .leftMouseDragged { tellLater(Move(isScroll: false, tag: touched?.tag ?? 0, at: at, time: time)) } else {
			pressed = nil
			touchEnded(at, time, cancelled: false)
		}
	}
	return event
}

// Escape asks the topmost Modal to close, as a phone's back gesture does.
private let escape: Any? = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
	guard event.keyCode == 53, let root = roots.first(where: { $0.window === event.window }),
		let modal = root.model.children.last(where: { $0.modal != nil }), modal.tag != 0 else { return event }
	modal.tell(.close, "")
	return nil
}

// A timer or an answer from the network may change nodes with no frame asked for: they are settled before SwiftUI draws.
private let settler: CFRunLoopObserver = {
	let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .min) { _, _ in neonSettle() }!
	CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
	return observer
}()

private extension RootView {
	func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
	func under(_ event: NSEvent) -> Bool {
		guard let frame = window?.contentView?.superview, let view = frame.hitTest(event.locationInWindow) else { return false }
		return !(view is NSScroller) && view.isDescendant(of: self)
	}
}

private func openRoot(_ handle: UnsafeMutableRawPointer, _ what: String) -> Int {
	guard let at = roots.firstIndex(where: { Unmanaged.passUnretained($0.model).toOpaque() == handle }) else {
		fatalError("neon swiftui host: \(what) on a handle nimAttach did not return or nimDetach released")
	}
	return at
}

@_cdecl("neonOpenRoot") func neonOpenRoot(_ parent: UnsafeMutableRawPointer, _ scale: Float, _ width: Float, _ height: Float) -> UnsafeMutableRawPointer {
	_ = (mouse, escape, settler)
	startMoves()
	let above = Unmanaged<NSView>.fromOpaque(parent).takeUnretainedValue(), made = Model(.view)
	if roots.contains(where: { $0.superview === above }) { fatalError("neon swiftui host: nimAttach on a view that already holds a Neon root") }
	made.frame.size = CGSize(width: CGFloat(width), height: CGFloat(height))
	made.isRoot = true
	let root = RootView(made, above.bounds)
	neonScheme(NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 1 : 0)
	if roots.isEmpty { (desk.pixels, desk.screen) = (Double(scale), made.frame.size) }
	root.resting = above.window?.firstResponder
	above.window?.autorecalculatesKeyViewLoop = true
	above.addSubview(root)
	roots.append(root)
	return Unmanaged.passUnretained(made).toOpaque()
}
@_cdecl("neonRestingResponder") func neonRestingResponder(_ view: NSView) -> NSResponder? { roots.first { $0.window === view.window }?.resting }
@_cdecl("neonSizeRoot") func neonSizeRoot(_ root: UnsafeMutableRawPointer, _ scale: Float, _ width: Float, _ height: Float) {
	let at = openRoot(root, "nimResize"), m = roots[at].model
	m.frame.size = CGSize(width: CGFloat(width), height: CGFloat(height))
	m.raise(.placed)
	if at == 0 { (desk.pixels, desk.screen) = (Double(scale), m.frame.size) }
}
@_cdecl("neonCloseRoot") func neonCloseRoot(_ root: UnsafeMutableRawPointer) {
	let at = openRoot(root, "nimDetach")
	if at == 0 { fatalError("neon swiftui host: nimDetach on the first root, which nimShutdown ends") }
	roots[at].model.isRoot = false
	if pressed === roots[at] {
		pressed = nil
		dropDrags()
		touchEnded(.zero, systemTime, cancelled: true)
	}
	roots.remove(at: at).removeFromSuperview()
}

// How many nodes hold the prop with this value, for a check (src/platform/macos/handoff.h nimStoredAccessibility).
@_cdecl("neonCountStored") func neonCountStored(_ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>) -> Int32 {
	let want = String(cString: value)
	func count(_ m: Model) -> Int32 { m.children.reduce(m.spoken[String(cString: name)] == want ? 1 : 0) { $0 + count($1) } }
	return roots.reduce(0) { $0 + count($1.model) }
}
@_cdecl("neonLabelled") func neonLabelled(_ content: UnsafeMutableRawPointer, _ label: UnsafePointer<CChar>) -> UnsafeMutableRawPointer? {
	let content = Unmanaged<NSView>.fromOpaque(content).takeUnretainedValue(), want = String(cString: label)
	func find(_ m: Model) -> Model? {
		if m.said("accessibilityLabel") == want { return m }
		for child in m.children { if let found = find(child) { return found } }
		return nil
	}
	return roots.first { $0.isDescendant(of: content) }.flatMap { find($0.model) }.map { Unmanaged.passUnretained($0).toOpaque() }
}
#endif
