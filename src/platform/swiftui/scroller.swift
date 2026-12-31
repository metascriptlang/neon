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

#if os(watchOS)
struct ScrollerView: View {
	let model: Model
	@State private var position = ScrollPosition()

	var body: some View {
		let _ = model.drawn
		let size = model.frame.size, options = model.scroll!
		optioned(ScrollView(axes) { Plane(model: model) }, options)
		.scrollPosition($position)
		.onScrollGeometryChange(for: CGPoint.self) { CGPoint(x: $0.contentOffset.x + $0.contentInsets.leading, y: $0.contentOffset.y + $0.contentInsets.top) } action: { _, offset in
			model.offset = offset
			follow(model)
			model.scrolled(0)
		}
		.onScrollPhaseChange { old, new in
			if new == .interacting { model.scrolled(1) }
			if old == .interacting { model.scrolled(2) }
			if new == .decelerating { model.scrolled(3) }
			if old == .decelerating { model.scrolled(4) }
		}
		.onAppear {
			model.jumps = { point, animated in
				if animated { withAnimation { position.scrollTo(point: point) } } else { position.scrollTo(point: point) }
			}
		}
		// A ScrollView draws and takes touches past its frame, up to the edge of the screen.
		.frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
	}

	@ViewBuilder private func optioned(_ view: some View, _ options: ScrollOptions) -> some View {
		let still = view
			.scrollDisabled(!options.enabled)
			.scrollIndicators(options.showsHorizontal ? .automatic : .hidden, axes: .horizontal)
			.scrollIndicators(options.showsVertical ? .automatic : .hidden, axes: .vertical)
			.scrollDismissesKeyboard(options.dismisses == "interactive" ? .interactively : options.dismisses == "on-drag" ? .immediately : .never)
		if options.pages { still.scrollTargetBehavior(.paging) } else if options.refreshes { still.refreshable { await refresh(options) } } else { still }
	}

	// SwiftUI shows its spinner until this returns: when the program is done, or at once if it began nothing.
	@MainActor private func refresh(_ options: ScrollOptions) async {
		model.scrolled(5)
		if options.refreshing { await withCheckedContinuation { options.settled = $0 } }
	}

	private var axes: Axis.Set { model.contentSize.width > model.frame.width + 0.5 ? (model.contentSize.height > model.frame.height + 0.5 ? [.horizontal, .vertical] : .horizontal) : model.scroll?.horizontal == true ? .horizontal : .vertical }
}
extension Model {
	var box: Model { self }
	func refit() {
		placed &+= 1
		redraw()
	}
	func jump(_ to: CGPoint, animated: Bool) {
		// SwiftUI scrolls at its next update, and the program may ask where a node is before that.
		if !animated { offset = CGPoint(x: min(max(0, to.x), max(0, contentSize.width - frame.width)), y: min(max(0, to.y), max(0, contentSize.height - frame.height))) }
		jumps?(to, animated)
	}
	func shift(_ by: CGSize) { jump(CGPoint(x: offset.x + by.width, y: offset.y + by.height), animated: false) }
	func set(_ name: String, _ text: String) -> Bool {
		let on = text == "true", scroll = self.scroll!
		switch name {
		case "horizontal": scroll.horizontal = on
		case "scrollEnabled": scroll.enabled = text != "false"
		case "showsHorizontalScrollIndicator": scroll.showsHorizontal = text != "false"
		case "showsVerticalScrollIndicator": scroll.showsVertical = text != "false"
		case "pagingEnabled": scroll.pages = on
		case "keyboardDismissMode": scroll.dismisses = text
		case "refreshEnabled": scroll.refreshes = on
		case "refreshing": scroll.refreshing = on
		default: return false
		}
		redraw()
		return true
	}
}
#else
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

#if os(iOS)
// src/platform/ios/bridge.m NeonScrollView.
final class ScrollBox: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
	private let model: Model
	let rows = RowsView()
	private let keyboardTap = UITapGestureRecognizer()
	private var persistsTaps = ""
	private var tint: UIColor?
	private var title: NSAttributedString?
	private var refreshing = false, refreshShown = false
	private var held = false, offsetKept = false

	init(_ model: Model) {
		self.model = model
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
		let end = CGPoint(x: min(max(0, to.x), max(0, contentSize.width - bounds.width)), y: min(max(0, to.y), max(0, contentSize.height - bounds.height)))
		if animated && contentOffset != end { model.scrolled(3) }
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
		model.scrolled(5)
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
		model.scrolled(0)
	}
	func scrollViewWillBeginDragging(_ view: UIScrollView) {
		held = true
		model.scrolled(1)
	}
	func scrollViewDidEndDragging(_ view: UIScrollView, willDecelerate: Bool) {
		model.scrolled(2)
		if willDecelerate { model.scrolled(3) } else { held = false }
	}
	func scrollViewDidEndDecelerating(_ view: UIScrollView) {
		held = false
		model.scrolled(4)
	}
	func scrollViewDidEndScrollingAnimation(_ view: UIScrollView) { model.scrolled(4) }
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

	func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		guard recognizer === keyboardTap else { return true }
		guard persistsTaps != "always", !typing.isEmpty else { return false }
		var root = model, handled = false
		while let above = root.parent { root = above }
		var at = hit(root, touch.location(in: nil))?.model
		while let m = at, m !== model {
			if m.kind == .input { return false }
			if m.pressable || m.kind == .toggle { handled = true }
			at = m.parent
		}
		return persistsTaps != "handled" || !handled
	}
	@objc private func dismissKeyboard() { window?.endEditing(true) }
}
#else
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
#endif
