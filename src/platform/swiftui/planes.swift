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
	guard let plane = plane(model), plane.leaves != nil, !plane.isStale else { return }
	plane.isStale = true
	stale.append(plane)
}

@_cdecl("neonSettle") func neonSettle() {
	if stale.isEmpty { return }
	let planes = stale
	stale = []
	for plane in planes {
		plane.isStale = false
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
// How many screens more a scroller's rows reach once the program rests (RowsView.fill).
let aheadAtRest: CGFloat = 3
var ahead = aheadAtRest
// `filling` adds the nearest row that is not held yet.
func showing(_ plane: Model, filling: Bool = false) -> [Model] {
	let w = plane.frame.width, h = plane.frame.height
	let seen = plane.kind == .scroll ? CGRect(x: plane.page.x * w / steps - beyond * w, y: plane.page.y * h / steps - beyond * h, width: w + w / steps + 2 * beyond * w, height: h + h / steps + 2 * beyond * h) : .infinite
	var out: [Model] = [], kept: Set<Model> = []
	// An input being typed in, a page and a player live on where they do not show.
	for alive in foreigns + typing {
		for m in alive.upward where !kept.insert(m).inserted { break }
	}
	let far = seen.insetBy(dx: -ahead * w, dy: -ahead * h)
	var next: (row: Model, at: Int, gap: CGFloat)?
	func walk(_ m: Model, _ x: CGFloat, _ y: CGFloat) {
		let at = CGRect(x: x + m.frame.minX, y: y + m.frame.minY, width: m.frame.width, height: m.frame.height)
		m.decide(plane)
		if plane.kind == .scroll { m.settleRow(in: plane) }
		if m.shows, !m.isNothing {
			let reach = m.isMoved || m.isTurned ? m.reach.offsetBy(dx: x, dy: y) : at
			let isNear = reach.intersects(seen) || kept.contains(m), isHeld = m.isHeldRow && reach.intersects(far)
			let isAway = isHeld && !isNear && ahead == aheadAtRest
			if m.isAway != isAway { m.isAway = isAway }
			if isNear || isHeld { out.append(m) } else if filling, reach.intersects(far) {
				let gap = max(seen.minY - reach.maxY, reach.minY - seen.maxY, seen.minX - reach.maxX, reach.minX - seen.maxX)
				if gap < next?.gap ?? .infinity { next = (m, out.count, gap) }
			}
		}
		if !m.whole { for child in m.children { walk(child, at.minX, at.minY) } }
	}
	for m in plane.children { walk(m, 0, 0) }
	if let next { out.insert(next.row, at: next.at) }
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
	if let scroller = plane.scroller {
		scroller.rows.show(now)
		return scroller.rows.fill(after: 0.2)
	}
	#endif
	plane.raise(.listed)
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
			let at = alone ? .zero : model.originInPlane, top = bounds.minY + at.y + model.sinks, plain = model.plain
			model.placedAs = plain
			view.place(at: CGPoint(x: bounds.minX + at.x, y: top), proposal: ProposedViewSize(width: model.frame.width, height: plain == .words ? nil : model.frame.height))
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

extension Model {
	// Moved and not turned: a row's view does that, with nothing for SwiftUI to do at each frame a header sticks.
	var slides: Bool {
		#if os(watchOS)
		false
		#else
		row && rows != nil && !isMoved && !carries && opacity == 1 && degrees == 0 && scale == .one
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
		raise(.placed)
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
	// Yoga gives no size to what is in a display of none. SwiftUI would still tell a screen reader of its words and buttons.
	var isNothing: Bool { isBlank && (kind != .view || speaks) }
	// An input keeps its focus, a page or a player lives on, and a scroller drops its own rows.
	private var isBlank: Bool { frame.isEmpty && modal == nil && [.view, .text, .image, .svg, .toggle, .spinner].contains(kind) && children.allSatisfy(\.isBlank) }

	// A scroller's view shows it already.
	var isHeldRow: Bool {
		#if os(watchOS)
		return false
		#else
		return rows != nil
		#endif
	}

	// Its view holds something that is this node's alone: what a person types, a page, an animation under way.
	var keeps: Bool { modal != nil || isMoved || ![.view, .text, .image].contains(kind) }

	var isInRow: Bool { upward.first { $0.row || $0.kind == .scroll }?.row == true }

	func settleRow(in plane: Model) {
		let area = frame.width * frame.height
		let now = kind == .view && !children.isEmpty && area > 0 && area <= plane.frame.width * plane.frame.height / 2
		if now == row { return }
		row = now
		// Until now another plane drew its children, and was told of their changes in its place.
		leaves = nil
		raise([.drawn, .listed, .placed])
	}
}

extension Model: Hashable {
	static func == (a: Model, b: Model) -> Bool { a === b }
	func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

extension View {
	// As large as what it is in, whatever that is, from the top left.
	func filling() -> some View { frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading) }
}
