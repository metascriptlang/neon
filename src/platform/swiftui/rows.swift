#if !os(watchOS)
import SwiftUI

// The rows of a scroller, each in a hosting view of its own: SwiftUI works only in the row that changed, and one that comes
// or goes costs the others nothing.
final class RowsView: PlatformView {
	private var shown: [Model: RowHost] = [:], spare: [RowHost] = []
	private weak var plane: Model?
	private var waits = false

	init(_ plane: Model) {
		self.plane = plane
		super.init(frame: .zero)
	}
	required init?(coder: NSCoder) { nil }

	// A row costs more to make than to scroll, so the ones further off are made while nothing scrolls, one at a time, as React
	// Native's VirtualizedList renders its window in batches.
	func fill(after seconds: Double) {
		guard !waits, let offset = plane?.offset else { return }
		waits = true
		DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
			guard let self, let plane else { return }
			waits = false
			if window == nil { return }
			if plane.offset != offset { return fill(after: 0.2) }
			let now = showing(plane, filling: true)
			if plane.leaves?.elementsEqual(now, by: ===) == true { return }
			plane.leaves = now
			show(now)
			fill(after: 0.008)
		}
	}

	#if os(macOS)
	typealias RowHost = NSHostingView<Row>
	override var isFlipped: Bool { true }
	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		fill(after: 0.2)
	}
	private func view(_ row: RowHost) -> PlatformView { row }
	private func insert(_ view: PlatformView, _ at: Int) { if at < subviews.count { addSubview(view, positioned: .below, relativeTo: subviews[at]) } else { addSubview(view) } }
	#else
	typealias RowHost = UIHostingController<Row>
	override func didMoveToWindow() {
		super.didMoveToWindow()
		fill(after: 0.2)
	}
	private func view(_ row: RowHost) -> PlatformView { row.view }
	private func insert(_ view: PlatformView, _ at: Int) { insertSubview(view, at: at) }
	#endif

	// A row that goes leaves its view to one that comes, in the window all the while: to leave it and come back costs as much
	// as the change itself.
	func show(_ now: [Model]) {
		let kept = Set(now)
		for (m, row) in shown where !kept.contains(m) {
			(shown[m], m.rows, m.isAway) = (nil, nil, false)
			if m.keeps || spare.count >= now.count { view(row).removeFromSuperview() } else { spare.append(row) }
		}
		for (at, m) in now.enumerated() {
			m.rows = self
			let row = shown[m] ?? reuse(m) ?? hosting(Row(model: m))
			if shown[m] == nil {
				shown[m] = row
				put(m, view(row))
			}
			if at >= subviews.count || subviews[at] !== view(row) { insert(view(row), at) }
		}
		while spare.count > now.count { view(spare.removeLast()).removeFromSuperview() }
		for row in spare { view(row).isHidden = true }
	}
	private func reuse(_ m: Model) -> RowHost? {
		guard !m.keeps, let row = spare.popLast() else { return nil }
		row.rootView = Row(model: m)
		view(row).isHidden = false
		return row
	}
	func arrange() { for (m, row) in shown { put(m, view(row)) } }
	func slide(_ m: Model) { if let row = shown[m] { put(m, view(row)) } }
	private func put(_ m: Model, _ view: PlatformView) {
		var at = CGRect(origin: m.originInPlane, size: m.frame.size)
		if m.slides { at = at.offsetBy(dx: m.shift.width, dy: m.shift.height) }
		if view.frame != at { view.frame = at }
	}
}

struct Row: View {
	let model: Model
	var body: some View { Placed(plane: model, placed: model.drawn, alone: true) { LeafView(model: model) } }
}
#endif
