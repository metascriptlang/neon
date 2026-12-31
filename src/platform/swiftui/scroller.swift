import SwiftUI

extension Model {
	// How far it can scroll, and the offset it takes for one that was asked for.
	var room: CGSize { CGSize(width: max(0, contentSize.width - frame.width), height: max(0, contentSize.height - frame.height)) }
	func clamped(_ to: CGPoint) -> CGPoint { CGPoint(x: min(max(0, to.x), room.width), y: min(max(0, to.y), room.height)) }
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
