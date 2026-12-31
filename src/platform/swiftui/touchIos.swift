#if os(iOS)
import SwiftUI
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
	private var began: Touched?, beganAt: TimeInterval = 0

	init(_ root: Model) {
		self.root = root
		super.init(target: nil, action: nil)
		(cancelsTouchesInView, delaysTouchesBegan, delaysTouchesEnded, delegate) = (false, false, false, self)
	}

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
		for touch in touches {
			if finger != nil { ignore(touch, for: event); continue }
			(finger, beganAt) = (touch, touch.timestamp)
			began = touchBegan(root, touch.location(in: nil), touch.timestamp * 1000, local: touch.location(in: view))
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
		leave(cancelled: how == .cancelled || beganAt == ScrollBox.dismissing)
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
		began = nil
	}

	override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
	override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
		guard let view, let theirs = other.view else { return true }
		return !theirs.isDescendant(of: view)
	}
}
#endif
