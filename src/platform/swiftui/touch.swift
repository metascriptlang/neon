import CoreText
import SwiftUI

// A press and a drag as the older hosts report them: every phase of one finger or of the mouse, at its place in the
// window, for the innermost node with a tag. SwiftUI tells neither where nor when to a view that must not take the event.
struct Touched {
	let model: Model, tag: Int32
	func holds(_ at: CGPoint) -> Bool {
		var root = model
		while let parent = root.parent { root = parent }
		guard let found = hit(root, at), found.model.isIn(model) else { return false }
		return tag == model.tag || found.model.tagAt(found.local) == tag
	}
}

private var touched: Touched?

// The root of an InputAccessoryView is not the whole of its window: `local` is the place in it.
func touchBegan(_ root: Model, _ at: CGPoint, _ time: Double, local: CGPoint? = nil) -> Touched? {
	if touched != nil { return nil }
	guard let found = hit(root, local ?? at) else { return nil }
	var tag = found.model.tagAt(found.local), model = found.model
	while tag == 0, let parent = model.parent { (model, tag) = (parent, parent.tag) }
	touched = Touched(model: model, tag: tag)
	neonTouch(tag, 0, Float(at.x), Float(at.y), time)
	return touched
}

func touchMoved(_ at: CGPoint, _ time: Double) {
	if let touched { neonTouch(touched.tag, 4, Float(at.x), Float(at.y), time) }
}

func touchEnded(_ at: CGPoint, _ time: Double, cancelled: Bool) {
	guard let now = touched else { return }
	touched = nil
	#if os(macOS)
	// AppKit's host takes a press only from a release on what was pressed.
	let cancelled = cancelled || !now.holds(at)
	#endif
	if cancelled { return neonTouch(now.tag, 3, Float(at.x), Float(at.y), time) }
	neonTouch(now.tag, 1, Float(at.x), Float(at.y), time)
	neonTouch(now.tag, 2, Float(at.x), Float(at.y), time)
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
	fileprivate var bounded: Bool { clips || kind == .scroll }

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
	fileprivate func tagAt(_ point: CGPoint) -> Int32 {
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

#if os(iOS)
import UIKit.UIGestureRecognizerSubclass

// Lies over nothing and takes no touch: it puts the recognizer on the view SwiftUI draws the whole window in.
struct TouchWatch: UIViewRepresentable {
	let root: Model
	func makeUIView(context: Context) -> Anchor { Anchor(root) }
	func updateUIView(_ view: Anchor, context: Context) {}

	final class Anchor: UIView {
		private let touches: Touches
		init(_ root: Model) {
			touches = Touches(root)
			super.init(frame: .zero)
			isUserInteractionEnabled = false
		}
		required init?(coder: NSCoder) { nil }
		override func didMoveToWindow() {
			super.didMoveToWindow()
			window?.rootViewController?.view.addGestureRecognizer(touches)
		}
	}
}

// src/platform/ios/bridge.m NeonRootTouchHandler: it hears every touch, keeps none from the views and gives way to none.
final class Touches: UIGestureRecognizer, UIGestureRecognizerDelegate {
	private let root: Model
	private var finger: UITouch?
	private var began: Touched?

	init(_ root: Model) {
		self.root = root
		super.init(target: nil, action: nil)
		(cancelsTouchesInView, delaysTouchesBegan, delaysTouchesEnded, delegate) = (false, false, false, self)
	}

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
		for touch in touches {
			if finger != nil { ignore(touch, for: event); continue }
			finger = touch
			began = touchBegan(root, touch.location(in: nil), touch.timestamp * 1000, local: touch.location(in: view))
			holding = self
		}
		state = .began
	}
	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
		guard let finger, touches.contains(finger) else { return }
		touchMoved(finger.location(in: nil), finger.timestamp * 1000)
		state = .changed
	}
	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { end(touches, .ended) }
	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { end(touches, .cancelled) }
	private func end(_ touches: Set<UITouch>, _ how: State) {
		guard let finger, touches.contains(finger) else { return }
		leave(cancelled: how == .cancelled)
		state = how
	}
	override func reset() {
		super.reset()
		leave(cancelled: true)
	}
	private func leave(cancelled: Bool) {
		guard let last = finger else { return }
		finger = nil
		if began != nil { touchEnded(last.location(in: nil), last.timestamp * 1000, cancelled: cancelled) }
		(began, holding) = (nil, nil)
	}

	override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
	override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
		guard let view, let theirs = other.view else { return true }
		return !theirs.isDescendant(of: view)
	}

	// A node that holds the touch keeps it from the scrollers it lies in: their drag is given up for this touch.
	func hold(_ holder: Model) {
		var scrollers: [Model] = [], at: Model? = began?.model
		while let m = at { if m.kind == .scroll { scrollers.append(m) }; at = m.parent }
		var views: [UIScrollView] = [], up = finger?.view
		while let v = up { if let scroll = v as? UIScrollView { views.append(scroll) }; up = v.superview }
		for (model, view) in zip(scrollers, views) where holder.isIn(model) {
			view.panGestureRecognizer.isEnabled = false
			view.panGestureRecognizer.isEnabled = true
		}
	}
}
private weak var holding: Touches?
#endif

extension Model {
	func isIn(_ above: Model) -> Bool {
		var at: Model? = self
		while let m = at { if m === above { return true }; at = m.parent }
		return false
	}
}

@_cdecl("niSetResponder") func niSetResponder(_ view: UnsafeMutableRawPointer, _ block: Int32) {
	#if os(iOS)
	if block != 0 { holding?.hold(model(view)) }
	#endif
}
@_cdecl("niClearResponder") func niClearResponder() {}
