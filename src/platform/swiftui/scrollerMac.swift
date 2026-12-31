#if os(macOS)
import SwiftUI

// src/platform/macos/bridge.m NeonScroll.
final class ScrollBox: NSScrollView {
	private let model: Model
	let rows = RowsView()
	private var enabled = true, pages = false

	init(_ model: Model) {
		self.model = model
		super.init(frame: CGRect(origin: .zero, size: model.frame.size))
		(drawsBackground, automaticallyAdjustsContentInsets, scrollerStyle) = (false, false, .overlay)
		(hasVerticalScroller, hasHorizontalScroller, autohidesScrollers) = (true, true, true)
		documentView = rows
		contentView.postsBoundsChangedNotifications = true
		NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: contentView)
		NotificationCenter.default.addObserver(self, selector: #selector(left), name: NSScrollView.didEndLiveScrollNotification, object: self)
	}
	required init?(coder: NSCoder) { nil }

	private var room: CGSize { CGSize(width: max(0, model.contentSize.width - model.frame.width), height: max(0, model.contentSize.height - model.frame.height)) }

	func refit() {
		rows.frame = CGRect(origin: .zero, size: model.contentSize)
		let now = contentView.bounds.origin
		if now.x > room.width || now.y > room.height || now.x < 0 || now.y < 0 { jump(now, animated: false) }
	}
	override func setFrameSize(_ size: NSSize) {
		super.setFrameSize(size)
		refit()
	}

	func jump(_ to: CGPoint, animated: Bool) {
		if frame.size != model.frame.size { super.setFrameSize(model.frame.size) }
		let end = CGPoint(x: min(max(0, to.x), room.width), y: min(max(0, to.y), room.height))
		if animated {
			NSAnimationContext.runAnimationGroup { step in
				step.duration = 0.25
				contentView.animator().setBoundsOrigin(end)
			}
		} else { contentView.scroll(to: end) }
		reflectScrolledClipView(contentView)
	}
	func shift(_ by: CGSize) { jump(CGPoint(x: contentView.bounds.minX + by.width, y: contentView.bounds.minY + by.height), animated: false) }

	func set(_ name: String, _ value: String) -> Bool {
		switch name {
		case "horizontal", "keyboardShouldPersistTaps", "keyboardDismissMode": break
		case "scrollEnabled": enabled = value != "false"
		case "showsHorizontalScrollIndicator": hasHorizontalScroller = value != "false"
		case "showsVerticalScrollIndicator": hasVerticalScroller = value != "false"
		case "pagingEnabled": pages = value == "true"
		default: return value != "true"
		}
		return true
	}

	// Whether the gesture under way goes on to the scroller around: this one is disabled, or has no room that way.
	private var handsOn: Bool?
	override func scrollWheel(with event: NSEvent) {
		if event.phase == .began || event.phase == .mayBegin || event.phase.isEmpty && event.momentumPhase.isEmpty { handsOn = nil }
		let x = abs(event.scrollingDeltaX), y = abs(event.scrollingDeltaY)
		if handsOn == nil, x + y > 0 { handsOn = !enabled || (x > y ? room.width : room.height) <= 0 }
		if handsOn ?? !enabled { nextResponder?.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
	}
	@objc private func moved() {
		model.offset = contentView.bounds.origin
		follow(model)
		model.scrolled(0)
	}
	@objc private func left() {
		guard pages else { return }
		let now = contentView.bounds.origin, page = model.frame.size
		jump(CGPoint(x: (now.x / page.width).rounded() * page.width, y: (now.y / page.height).rounded() * page.height), animated: true)
	}
}
#endif
