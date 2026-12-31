import SwiftUI

extension Model {
	func scrolled(_ phase: Int32) {
		if tag != 0 { neonScrolled(tag, phase, Float(offset.x), Float(offset.y), Float(frame.width), Float(frame.height), Float(contentSize.width), Float(contentSize.height)) }
	}
}

@_cdecl("niScrollSetContentSize") func niScrollSetContentSize(_ view: UnsafeMutableRawPointer, _ w: Float, _ h: Float) {
	let m = model(view), size = CGSize(width: CGFloat(w), height: CGFloat(h))
	if m.contentSize == size { return }
	m.contentSize = size
	m.box.refit()
}
@_cdecl("niScrollTo") func niScrollTo(_ view: UnsafeMutableRawPointer, _ x: Float, _ y: Float, _ animated: Int32) { model(view).box.jump(CGPoint(x: CGFloat(x), y: CGFloat(y)), animated: animated != 0) }
@_cdecl("niScrollShift") func niScrollShift(_ view: UnsafeMutableRawPointer, _ dx: Float, _ dy: Float) { model(view).box.shift(CGSize(width: CGFloat(dx), height: CGFloat(dy))) }
@_cdecl("niScrollOffsetX") func niScrollOffsetX(_ view: UnsafeMutableRawPointer) -> Float { Float(model(view).offset.x) }
@_cdecl("niScrollOffsetY") func niScrollOffsetY(_ view: UnsafeMutableRawPointer) -> Float { Float(model(view).offset.y) }
@_cdecl("niScrollSetOption") func niScrollSetOption(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>) {
	if !model(view).box.set(String(cString: name), String(cString: value)) { unwritten("scroll option \(String(cString: name))=\(String(cString: value))") }
}

#if !os(watchOS)
// The system's own scroll view: SwiftUI walks every view under a ScrollView of its at each frame of a scroll, and here it
// hears nothing until other rows show.
struct ScrollerView: PlatformHolder {
	let model: Model
	#if os(macOS)
	func makeNSView(context: Context) -> ScrollBox { model.box }
	func updateNSView(_ view: ScrollBox, context: Context) {}
	func sizeThatFits(_ size: ProposedViewSize, nsView: ScrollBox, context: Context) -> CGSize? { model.frame.size }
	#else
	func makeUIView(context: Context) -> ScrollBox { model.box }
	func updateUIView(_ view: ScrollBox, context: Context) {}
	func sizeThatFits(_ size: ProposedViewSize, uiView: ScrollBox, context: Context) -> CGSize? { model.frame.size }
	#endif
}

extension Model {
	var box: ScrollBox {
		if let scroller { return scroller }
		let made = MainActor.assumeIsolated { ScrollBox(self) }
		scroller = made
		leaves = []
		made.refit()
		list(self)
		return made
	}
}

#endif
