#if os(iOS)
import SwiftUI

// src/platform/ios/bridge.m NeonScrollView.
final class ScrollBox: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
	private let model: Model
	let rows: RowsView
	private let keyboardTap = UITapGestureRecognizer()
	private var persistsTaps = ""
	private var tint: UIColor?
	private var title: NSAttributedString?
	private var refreshing = false, refreshShown = false
	private var held = false, offsetKept = false

	init(_ model: Model) {
		self.model = model
		rows = RowsView(model)
		super.init(frame: CGRect(origin: .zero, size: model.frame.size))
		(delegate, delaysContentTouches, contentInsetAdjustmentBehavior, alwaysBounceVertical) = (self, false, .never, true)
		addSubview(rows)
		keyboardTap.addTarget(self, action: #selector(dismissKeyboard))
		keyboardTap.delegate = self
		addGestureRecognizer(keyboardTap)
	}
	required init?(coder: NSCoder) { nil }

	func refit() {
		keepingOffset { contentSize = model.contentSize }
		rows.frame = CGRect(origin: .zero, size: model.contentSize)
	}

	func jump(_ to: CGPoint, animated: Bool) {
		if bounds.size != model.frame.size { frame.size = model.frame.size }
		let end = model.clamped(to)
		if animated && contentOffset != end { model.tellScroll(.beginMomentum) }
		setContentOffset(end, animated: animated)
	}
	func shift(_ by: CGSize) { contentOffset = CGPoint(x: contentOffset.x + by.width, y: contentOffset.y + by.height) }

	func set(_ name: String, _ value: String) -> Bool {
		let on = value == "true", unlessOff = value.isEmpty || on
		switch name {
		case "horizontal": (alwaysBounceHorizontal, alwaysBounceVertical) = (on, !on)
		case "scrollEnabled": isScrollEnabled = unlessOff
		case "showsHorizontalScrollIndicator": showsHorizontalScrollIndicator = unlessOff
		case "showsVerticalScrollIndicator": showsVerticalScrollIndicator = unlessOff
		case "pagingEnabled": isPagingEnabled = on
		case "keyboardDismissMode": keyboardDismissMode = value == "interactive" ? .interactive : value == "on-drag" ? .onDrag : .none
		case "keyboardShouldPersistTaps": persistsTaps = value
		case "refreshColors", "refreshBackgroundColor": break
		case "refreshTintColor":
			tint = cssColor(value).map { UIColor($0) }
			refreshControl?.tintColor = tint
		case "refreshTitle":
			title = value.isEmpty ? nil : NSAttributedString(string: value)
			refreshControl?.attributedTitle = title
		case "refreshEnabled": if on { addRefresh() } else { refreshControl = nil }
		case "refreshing":
			if on { addRefresh() }
			refresh(on)
		default: return false
		}
		return true
	}

	private func addRefresh() {
		if refreshControl != nil { return }
		let control = UIRefreshControl()
		control.addTarget(self, action: #selector(pulled), for: .valueChanged)
		(control.tintColor, control.attributedTitle) = (tint, title)
		refreshControl = control
	}
	@objc private func pulled() {
		model.tellScroll(.refresh)
		if !refreshing { refreshControl?.endRefreshing() }
	}
	private func refresh(_ on: Bool) {
		refreshing = on
		if on { return setNeedsLayout() }
		if refreshShown && contentOffset.y < -contentInset.top { setContentOffset(CGPoint(x: contentOffset.x, y: -contentInset.top), animated: false) }
		refreshShown = false
		refreshControl?.endRefreshing()
	}
	override func layoutSubviews() {
		super.layoutSubviews()
		guard refreshing, !refreshShown, window != nil, let refreshControl, !refreshControl.isRefreshing else { return }
		refreshShown = true
		refreshControl.sizeToFit()
		setContentOffset(CGPoint(x: contentOffset.x, y: contentOffset.y - refreshControl.bounds.height), animated: false)
		refreshControl.beginRefreshing()
	}

	// What the program places under a finger does not move the scroll.
	private func keepingOffset(_ change: () -> Void) {
		let before = offsetKept
		offsetKept = held
		change()
		offsetKept = before
	}
	override var contentOffset: CGPoint {
		get { super.contentOffset }
		set { if !offsetKept { super.contentOffset = newValue } }
	}
	override var frame: CGRect {
		get { super.frame }
		set { keepingOffset { super.frame = newValue } }
	}

	func scrollViewDidScroll(_ view: UIScrollView) {
		model.offset = contentOffset
		follow(model)
		model.tellScroll(.moved)
	}
	func scrollViewWillBeginDragging(_ view: UIScrollView) {
		held = true
		model.tellScroll(.beginDrag)
	}
	func scrollViewDidEndDragging(_ view: UIScrollView, willDecelerate: Bool) {
		model.tellScroll(.endDrag)
		if willDecelerate { model.tellScroll(.beginMomentum) } else { held = false }
	}
	func scrollViewDidEndDecelerating(_ view: UIScrollView) {
		held = false
		model.tellScroll(.endMomentum)
	}
	func scrollViewDidEndScrollingAnimation(_ view: UIScrollView) { model.tellScroll(.endMomentum) }
	func scrollViewShouldScrollToTop(_ view: UIScrollView) -> Bool {
		held = true
		return true
	}
	func scrollViewDidScrollToTop(_ view: UIScrollView) { held = false }
	override func didMoveToWindow() {
		super.didMoveToWindow()
		if window == nil { held = false }
	}

	// The program hears the move that starts a drag first, and a node of its that holds the touch keeps it.
	override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
		guard super.gestureRecognizerShouldBegin(recognizer) else { return false }
		return recognizer !== panGestureRecognizer || !blocks(model, recognizer.location(in: nil))
	}

	// A drag that starts on a control scrolls too, where UIKit would leave it to the control.
	override func touchesShouldCancel(in view: UIView) -> Bool { !isHeld(in: model) }

	// When the last touch began that a scroller took to put the keyboard away. It presses nothing.
	static var dismissing: TimeInterval = -1
	func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		guard recognizer === keyboardTap else { return true }
		guard persistsTaps != "always", !typing.isEmpty, NeonController.keyboard > 0 else { return false }
		let under = hit(model.root, touch.location(in: nil))?.model.upward.prefix { $0 !== model } ?? []
		if under.contains(where: { $0.kind == .input }) { return false }
		if persistsTaps == "handled", under.contains(where: { $0.pressable || $0.kind == .toggle }) { return false }
		Self.dismissing = touch.timestamp
		return true
	}
	// UIKit asks these only for a screen reader or a keyboard that moves about, which may go to any row: all are held from
	// then on, as React Native's ScrollView stops culling (RCTScrollViewComponentView accessibilityElementCount).
	override func accessibilityElementCount() -> Int {
		holdAll()
		return super.accessibilityElementCount()
	}
	override func focusItems(in rect: CGRect) -> [UIFocusItem] {
		holdAll()
		return super.focusItems(in: rect)
	}
	private var holdsAll = false
	private func holdAll() {
		if holdsAll { return }
		(holdsAll, ahead) = (true, 1e5)
		rows.fill(after: 0)
	}

	@objc private func dismissKeyboard() { window?.endEditing(true) }
}
#endif
