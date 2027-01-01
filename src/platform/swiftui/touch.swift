import CoreText
import SwiftUI

// A press and a drag as the older hosts report them: every phase of one finger or of the mouse, at its place in the
// window, for the innermost node with a tag. SwiftUI tells neither where nor when to a view that must not take the event.
struct Touched {
	let model: Model, tag: Int32
	func holds(_ at: CGPoint) -> Bool {
		guard let found = hit(model.root, at), found.model.isIn(model) else { return false }
		return tag == model.tag || found.model.tagAt(found.local) == tag
	}
}

private(set) var touched: Touched?

// The root of an InputAccessoryView is not the whole of its window: `local` is the place in it.
func touchBegan(_ root: Model, _ at: CGPoint, _ time: Double, local: CGPoint? = nil) -> Touched? {
	if touched != nil { return nil }
	guard let found = hit(root, local ?? at) else { return nil }
	let own = found.model.tagAt(found.local), model = own != 0 ? found.model : found.model.upward.first { $0.tag != 0 } ?? found.model.root
	let tag = own != 0 ? own : model.tag
	touched = Touched(model: model, tag: tag)
	tellTouch(tag, .down, at, time)
	return touched
}

func touchMoved(_ at: CGPoint, _ time: Double) {
	if let touched { tellTouch(touched.tag, .move, at, time) }
}

func touchEnded(_ at: CGPoint, _ time: Double, cancelled: Bool) {
	#if os(macOS)
	tellMoves()
	#endif
	guard let now = touched else { return }
	touched = nil
	#if os(macOS)
	dropDrags()
	// AppKit's host takes a press only from a release on what was pressed.
	let cancelled = cancelled || !now.holds(at)
	#endif
	if cancelled { return tellTouch(now.tag, .cancel, at, time) }
	tellTouch(now.tag, .up, at, time)
	tellTouch(now.tag, .press, at, time)
}

// What a point falls on, topmost first, as src/platform/macos/bridge.m hitIn.
func hit(_ root: Model, _ at: CGPoint) -> (model: Model, local: CGPoint)? {
	for child in root.children.reversed() { if let found = hitIn(child, at) { return found } }
	return nil
}

private func hitIn(_ m: Model, _ point: CGPoint) -> (model: Model, local: CGPoint)? {
	guard m.kind != .accessory, m.opacity >= 0.01, let local = m.fromParent(point) else { return nil } // UIKit passes what does not show
	let bounds = CGRect(origin: .zero, size: m.frame.size)
	if m.bounded ? bounds.contains(local) : true {
		let inside = CGPoint(x: local.x + m.offset.x, y: local.y + m.offset.y)
		for child in m.children.reversed() { if let found = hitIn(child, inside) { return found } }
	}
	let slop = m.slop
	let reach = CGRect(x: -slop.leading, y: -slop.top, width: bounds.width + slop.leading + slop.trailing, height: bounds.height + slop.top + slop.bottom)
	return reach.contains(local) && (m.kind != .text || m.pressable) ? (m, local) : nil
}

extension Model {
	// Shows nothing of its children past its edge.
	var bounded: Bool { clips || kind == .scroll }

	// CSS turns a view about its middle: scaled, then rotated, then moved.
	private var turn: CGAffineTransform {
		CGAffineTransform(translationX: frame.midX + shift.width, y: frame.midY + shift.height)
			.rotated(by: degrees * .pi / 180).scaledBy(x: scale.width, y: scale.height)
			.translatedBy(x: -frame.width / 2, y: -frame.height / 2)
	}
	func fromParent(_ point: CGPoint) -> CGPoint? {
		if !isTurned { return CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }
		return scale.width * scale.height == 0 ? nil : point.applying(turn.inverted())
	}
	func toParent(_ rect: CGRect) -> CGRect { isTurned ? rect.applying(turn) : rect.offsetBy(dx: frame.minX, dy: frame.minY) }

	// The tag of the stretch of text under the point, else the node's own.
	func tagAt(_ point: CGPoint) -> Int32 {
		if !runs.contains(where: { $0.tag != 0 }) { return tag }
		let setter = CTFramesetterCreateWithAttributedString(lettered)
		let shown = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: frame.width, height: 1e6), transform: nil), nil)
		let lines = CTFrameGetLines(shown) as! [CTLine]
		var origins = [CGPoint](repeating: .zero, count: lines.count)
		CTFrameGetLineOrigins(shown, CFRange(), &origins)
		// The lines are drawn a little further apart than Core Text sets them.
		let set = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: frame.width, height: .greatestFiniteMagnitude), nil).height
		let y = point.y * set / max(1, fit(lettered, frame.width, nil).height)
		for (line, origin) in zip(lines, origins).prefix(self.lines ?? .max) {
			var ascent: CGFloat = 0, descent: CGFloat = 0
			let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
			let baseline = 1e6 - origin.y
			guard baseline - ascent - 4...baseline + descent + 4 ~= y, origin.x - 4...origin.x + width + 4 ~= point.x else { continue }
			let index = CTLineGetStringIndexForPosition(line, CGPoint(x: point.x - origin.x, y: 0))
			var from = 0
			for run in runs {
				let to = from + run.text.utf16.count
				if run.tag != 0, from..<to ~= index { return run.tag }
				from = to
			}
		}
		return tag
	}
}

private weak var holder: Model?
@_cdecl("niSetResponder") func niSetResponder(_ view: UnsafeMutableRawPointer, _ block: Int32) { holder = block != 0 ? model(view) : nil }
@_cdecl("niClearResponder") func niClearResponder() { holder = nil }

// Whether a node in the scroller holds the touch that would drag it. The program hears that move first and may take hold on it.
func blocks(_ scroller: Model, _ at: CGPoint) -> Bool {
	if let touched, touched.model !== scroller, touched.model.isIn(scroller) { touchMoved(at, systemTime) }
	return isHeld(in: scroller)
}
func isHeld(in scroller: Model) -> Bool { holder !== scroller && holder?.isIn(scroller) == true }
