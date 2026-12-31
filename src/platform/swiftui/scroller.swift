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
			let now = CGPoint(x: (offset.x * steps / max(size.width, 1)).rounded(.down), y: (offset.y * steps / max(size.height, 1)).rounded(.down))
			if now != model.page {
				model.page = now
				list(model)
				model.placed &+= 1
			}
			scrolled(0)
		}
		.onScrollPhaseChange { old, new in
			if new == .interacting { scrolled(1) }
			if old == .interacting { scrolled(2) }
			if new == .decelerating { scrolled(3) }
			if old == .decelerating { scrolled(4) }
		}
		.onAppear {
			model.jump = { point, animated in
				if animated { withAnimation { position.scrollTo(point: point) } } else { position.scrollTo(point: point) }
			}
		}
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
		scrolled(5)
		if options.refreshing { await withCheckedContinuation { options.settled = $0 } }
	}

	private var axes: Axis.Set { model.contentSize.width > model.frame.width + 0.5 ? (model.contentSize.height > model.frame.height + 0.5 ? [.horizontal, .vertical] : .horizontal) : model.scroll?.horizontal == true ? .horizontal : .vertical }

	private func scrolled(_ phase: Int32) {
		neonScrolled(model.tag, phase, Float(model.offset.x), Float(model.offset.y), Float(model.frame.width), Float(model.frame.height), Float(model.contentSize.width), Float(model.contentSize.height))
	}
}
