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
		plane.placed &+= 1
	}
	#if os(macOS)
	heardAnew()
	#endif
}

// The live pages, players and cameras.
var foreigns: [Model] = []

// What shows in the plane, in paint order. A scroller's plane reaches one step past the screen on each side.
let steps: CGFloat = 4
func showing(_ plane: Model) -> [Model] {
	let w = plane.frame.width, h = plane.frame.height
	let seen = plane.kind == .scroll ? CGRect(x: (plane.page.x - 1) * w / steps, y: (plane.page.y - 1) * h / steps, width: w + 3 * w / steps, height: h + 3 * h / steps) : .infinite
	var out: [Model] = [], kept: Set<Model> = []
	// An input being typed in, a page and a player live on where they do not show.
	for alive in foreigns + typing {
		var above: Model? = alive
		while let m = above, kept.insert(m).inserted { above = m.parent }
	}
	func walk(_ m: Model, _ x: CGFloat, _ y: CGFloat) {
		let at = CGRect(x: x + m.frame.minX, y: y + m.frame.minY, width: m.frame.width, height: m.frame.height)
		m.decide(plane)
		if m.shows, (m.isMoved || m.isTurned ? m.reach.offsetBy(dx: x, dy: y) : at).intersects(seen) || kept.contains(m) { out.append(m) }
		if !m.whole { for child in m.children { walk(child, at.minX, at.minY) } }
	}
	for m in plane.children { walk(m, 0, 0) }
	return out
}

func list(_ plane: Model) {
	let now = showing(plane)
	if let held = plane.leaves, held.elementsEqual(now, by: ===) { return }
	plane.leaves = now
	plane.listed &+= 1
}

// Yoga's places as they are. A stack would ask each of its views for its size and alignment whenever one changed.
struct Placed: Layout, Equatable {
	let plane: Model
	let placed: Int

	private var size: CGSize { plane.kind == .scroll ? plane.contentSize : plane.frame.size }

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { size }
	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		for (view, model) in zip(subviews, plane.held) {
			let at = model.originInPlane
			view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y + model.sinks), proposal: ProposedViewSize(model.frame.size))
		}
	}
	func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
	func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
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
		ForEach(model.held, id: \.self) { LeafView(model: $0) }
	}
}

extension Model {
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

extension Model: Hashable {
	static func == (a: Model, b: Model) -> Bool { a === b }
	func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
