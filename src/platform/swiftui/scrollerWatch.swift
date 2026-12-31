#if os(watchOS)
import SwiftUI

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
#endif
