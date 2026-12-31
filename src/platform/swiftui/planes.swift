import SwiftUI

// Planes whose views may be others or stand elsewhere; neonSettle works each out once the program's turn is over.
var stale: [Model] = []

// The one a child of the model would be drawn in.
func plane(_ model: Model?) -> Model? {
	var m = model
	while let at = m, !at.whole, at.parent != nil { m = at.parent }
	return m
}

func relist(from model: Model?) {
	guard let plane = plane(model), plane.leaves != nil, !stale.contains(where: { $0 === plane }) else { return }
	stale.append(plane)
}

@_cdecl("neonSettle") func neonSettle() {
	if stale.isEmpty { return }
	let planes = stale
	stale = []
	for plane in planes {
		list(plane)
		plane.arrange()
	}
	#if os(macOS)
	heardAnew()
	#endif
}

// The live pages, players and cameras.
var foreigns: [Model] = []

// What shows in the plane, in paint order. A scroller's plane is worked out eight times a screen and reaches a quarter of one
// past each edge.
private let steps: CGFloat = 8, beyond: CGFloat = 0.25
func showing(_ plane: Model) -> [Model] {
	let w = plane.frame.width, h = plane.frame.height
	let seen = plane.kind == .scroll ? CGRect(x: plane.page.x * w / steps - beyond * w, y: plane.page.y * h / steps - beyond * h, width: w + w / steps + 2 * beyond * w, height: h + h / steps + 2 * beyond * h) : .infinite
	var out: [Model] = [], kept: Set<Model> = []
	// An input being typed in, a page and a player live on where they do not show.
	for alive in foreigns + typing {
		var above: Model? = alive
		while let m = above, kept.insert(m).inserted { above = m.parent }
	}
	func walk(_ m: Model, _ x: CGFloat, _ y: CGFloat) {
		let at = CGRect(x: x + m.frame.minX, y: y + m.frame.minY, width: m.frame.width, height: m.frame.height)
		m.decide(plane)
		if plane.kind == .scroll { m.settleRow(in: plane) }
		if m.shows, !m.isNothing, (m.isMoved || m.isTurned ? m.reach.offsetBy(dx: x, dy: y) : at).intersects(seen) || kept.contains(m) { out.append(m) }
		if !m.whole { for child in m.children { walk(child, at.minX, at.minY) } }
	}
	for m in plane.children { walk(m, 0, 0) }
	return out
}

// Lists a scroller's plane again when its offset has passed a step.
func follow(_ m: Model) {
	let now = CGPoint(x: (m.offset.x * steps / max(m.frame.width, 1)).rounded(.down), y: (m.offset.y * steps / max(m.frame.height, 1)).rounded(.down))
	if now == m.page { return }
	m.page = now
	list(m)
}

func list(_ plane: Model) {
	let now = showing(plane)
	if let held = plane.leaves, held.elementsEqual(now, by: ===) { return }
	plane.leaves = now
	#if !os(watchOS)
	if let scroller = plane.scroller { return scroller.rows.show(now) }
	#endif
	plane.listed &+= 1
}

// Yoga's places as they are. A stack would ask each of its views for its size and alignment whenever one changed.
struct Placed: Layout, Equatable {
	let plane: Model
	let placed: Int
	// The plane is a leaf in a view of the system's own.
	var alone = false

	private var size: CGSize { plane.kind == .scroll && !alone ? plane.contentSize : plane.frame.size }

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { size }
	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		for (view, model) in zip(subviews, alone ? [plane] : plane.held) {
			let at = alone ? .zero : model.originInPlane, top = bounds.minY + at.y + model.sinks, side = model.side
			model.placedSide = side
			if let side {
				let share: CGFloat = side == .leading ? 0 : side == .center ? 0.5 : 1
				view.place(at: CGPoint(x: bounds.minX + at.x + share * model.frame.width, y: top), anchor: UnitPoint(x: share, y: 0), proposal: ProposedViewSize(width: model.frame.width, height: nil))
			} else {
				view.place(at: CGPoint(x: bounds.minX + at.x, y: top), proposal: ProposedViewSize(model.frame.size))
			}
		}
	}
	func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
	func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

// The views of a row that will show another row know their node by its place in it, and SwiftUI changes them where they stand.
struct Slot {
	enum ID: Hashable { case place(Int), own(Model) }
	let id: ID, model: Model
	static func all(_ plane: Model) -> [Slot] {
		let reused = plane.isInRow
		return plane.held.enumerated().map { at, m in Slot(id: reused && !m.keeps ? .place(at) : .own(m), model: m) }
	}
}

struct Plane: View {
	let model: Model
	var body: some View { Placed(plane: model, placed: model.placed) { Held(model: model) } }
}

// Apart from the plane, so that a view which only moves leaves the list alone.
struct Held: View {
	let model: Model
	var body: some View {
		let _ = model.listed
		// Without this each view is given a transition that fades, and what that asks of SwiftUI.
		ForEach(Slot.all(model), id: \.id) { LeafView(model: $0.model).transition(.identity) }
	}
}

#if !os(watchOS)
// The rows of a scroller, each in a hosting view of its own: SwiftUI works only in the row that changed, and one that comes
// or goes costs the others nothing.
final class RowsView: PlatformView {
	private var shown: [Model: RowHost] = [:], spare: [RowHost] = []

	#if os(macOS)
	typealias RowHost = NSHostingView<Row>
	override var isFlipped: Bool { true }
	private func host(_ m: Model) -> RowHost {
		let row = NSHostingView(rootView: Row(model: m))
		(row.safeAreaRegions, row.sizingOptions) = ([], [])
		return row
	}
	private func view(_ row: RowHost) -> PlatformView { row }
	private func insert(_ view: PlatformView, _ at: Int) { if at < subviews.count { addSubview(view, positioned: .below, relativeTo: subviews[at]) } else { addSubview(view) } }
	#else
	typealias RowHost = UIHostingController<Row>
	private func host(_ m: Model) -> RowHost {
		let row = UIHostingController(rootView: Row(model: m))
		row.safeAreaRegions = []
		row.view.backgroundColor = .clear
		return row
	}
	private func view(_ row: RowHost) -> PlatformView { row.view }
	private func insert(_ view: PlatformView, _ at: Int) { insertSubview(view, at: at) }
	#endif

	// A row that goes leaves its view to one that comes, in the window all the while: to leave it and come back costs as much
	// as the change itself.
	func show(_ now: [Model]) {
		let kept = Set(now)
		for (m, row) in shown where !kept.contains(m) {
			(shown[m], m.rows) = (nil, nil)
			if m.keeps || spare.count >= now.count { view(row).removeFromSuperview() } else { spare.append(row) }
		}
		for (at, m) in now.enumerated() {
			m.rows = self
			let row = shown[m] ?? reuse(m) ?? host(m)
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

extension Model {
	// Moved and not turned: a row's view does that, with nothing for SwiftUI to do at each frame a header sticks.
	var slides: Bool {
		#if os(watchOS)
		false
		#else
		row && rows != nil && !isMoved && !carries && opacity == 1 && degrees == 0 && scale == CGSize(width: 1, height: 1)
		#endif
	}
	func shift(by: CGSize) {
		#if !os(watchOS)
		if slides {
			shift = by
			return rows!.slide(self)
		}
		#endif
		turn(\.shift, by)
	}

	func arrange() {
		#if !os(watchOS)
		if let scroller { return scroller.rows.arrange() }
		#endif
		placed &+= 1
	}

	var held: [Model] {
		if let leaves { return leaves }
		let now = showing(self)
		leaves = now
		return now
	}

	var originInPlane: CGPoint {
		var x = frame.minX, y = frame.minY, m = parent
		while let above = m, !above.whole, above.parent != nil { (x, y, m) = (x + above.frame.minX, y + above.frame.minY, above.parent) }
		return CGPoint(x: x, y: y)
	}
}

extension Model {
	// Yoga gives no size to what is in a display of none. SwiftUI would still tell a screen reader of its words.
	fileprivate var isNothing: Bool { frame.isEmpty && [.text, .image, .svg].contains(kind) }

	// Its view holds something that is this node's alone: what a person types, a page, an animation under way.
	var keeps: Bool { modal != nil || isMoved || ![.view, .text, .image].contains(kind) }

	fileprivate var isInRow: Bool {
		var at: Model? = self
		while let m = at, m.kind != .scroll { if m.row { return true }; at = m.parent }
		return false
	}

	fileprivate func settleRow(in plane: Model) {
		let area = frame.width * frame.height
		let now = kind == .view && !children.isEmpty && area > 0 && area <= plane.frame.width * plane.frame.height / 2
		if now == row { return }
		row = now
		redraw()
	}
}

extension Model: Hashable {
	static func == (a: Model, b: Model) -> Bool { a === b }
	func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
