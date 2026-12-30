// Neon's native bridge (src/platform/native/bridge.h) on SwiftUI. The program edits a tree of models that Yoga has
// placed; SwiftUI is given the ones that show, each at its place. Neon knows what it changed, so SwiftUI observes three
// counters a model and works nothing out: `drawn` when the model itself has to be drawn again, `listed` when a plane holds
// other views than before, `placed` when they stand elsewhere. SwiftUI walks every view it holds at each frame of a scroll, so a plane holds no container and
// nothing far from the screen.
import CoreText
import ImageIO
import SwiftUI
#if os(macOS)
import AppKit
typealias NativeFont = NSFont
#else
import UIKit
typealias NativeFont = UIFont
#endif

enum ModelKind { case view, text, image, scroll }

@Observable
final class Model {
	private(set) var drawn = 0
	fileprivate(set) var listed = 0
	fileprivate(set) var placed = 0
	@ObservationIgnored let kind: ModelKind
	@ObservationIgnored var frame = CGRect.zero
	@ObservationIgnored var background: Color?
	@ObservationIgnored var radius: CGFloat = 0
	@ObservationIgnored var opacity = 1.0
	@ObservationIgnored var scale = CGSize(width: 1, height: 1)
	@ObservationIgnored var shift = CGSize.zero
	@ObservationIgnored var degrees = 0.0
	@ObservationIgnored var clips = false
	@ObservationIgnored var pressable = false
	@ObservationIgnored var label: String?
	@ObservationIgnored var hint: String?
	@ObservationIgnored var header = false
	@ObservationIgnored var lines: Int?
	@ObservationIgnored var text = ""
	@ObservationIgnored var color = Color.white
	@ObservationIgnored var size: CGFloat = 17
	@ObservationIgnored var bold = false
	@ObservationIgnored var align = TextAlignment.leading
	@ObservationIgnored var image: CGImage?
	@ObservationIgnored var contentSize = CGSize.zero
	@ObservationIgnored var children: [Model] = []
	@ObservationIgnored weak var parent: Model?
	@ObservationIgnored var tag: Int32 = 0
	@ObservationIgnored var offset = CGPoint.zero
	@ObservationIgnored var page = CGPoint.zero
	@ObservationIgnored var jump: ((CGPoint, Bool) -> Void)?
	// The views of this model's plane, once SwiftUI has asked for them.
	@ObservationIgnored fileprivate var leaves: [Model]?

	// Its children are drawn inside it, in a plane of its own.
	var whole: Bool { kind != .view || isTurned || clips || pressable }
	var shows: Bool { whole || background != nil || label != nil }

	func redraw() { drawn &+= 1 }
	func set<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		self[keyPath: field] = value
		redraw()
	}
	// For a field `whole` or `shows` reads.
	func place<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		self[keyPath: field] = value
		redraw()
		relist(from: parent)
		relist(from: self)
	}

	init(_ kind: ModelKind) { self.kind = kind }

	var isTurned: Bool { opacity != 1 || degrees != 0 || scale != CGSize(width: 1, height: 1) || shift != .zero }
	var native: NativeFont { NativeFont.systemFont(ofSize: size, weight: bold ? .bold : .regular) }
}

private func model(_ view: UnsafeMutableRawPointer) -> Model { Unmanaged<Model>.fromOpaque(view).takeUnretainedValue() }
private func made(_ kind: ModelKind) -> UnsafeMutableRawPointer { Unmanaged.passRetained(Model(kind)).toOpaque() }
private func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a)) }

@_cdecl("niViewCreate") func niViewCreate() -> UnsafeMutableRawPointer { made(.view) }
@_cdecl("niTextCreate") func niTextCreate() -> UnsafeMutableRawPointer { made(.text) }
@_cdecl("niImageCreate") func niImageCreate() -> UnsafeMutableRawPointer { made(.image) }
@_cdecl("niScrollCreate") func niScrollCreate() -> UnsafeMutableRawPointer { made(.scroll) }
@_cdecl("niInputCreate") func niInputCreate() -> UnsafeMutableRawPointer { fatalError("neon swiftui host: TextInput is not written yet") }
@_cdecl("niTextAreaCreate") func niTextAreaCreate() -> UnsafeMutableRawPointer { fatalError("neon swiftui host: TextInput is not written yet") }
@_cdecl("niViewRelease") func niViewRelease(_ view: UnsafeMutableRawPointer) {
	detach(model(view))
	Unmanaged<Model>.fromOpaque(view).release()
}

private func detach(_ child: Model) {
	relist(from: child.parent)
	child.parent?.children.removeAll { $0 === child }
	child.parent = nil
}

@_cdecl("niAddChild") func niAddChild(_ parent: UnsafeMutableRawPointer, _ child: UnsafeMutableRawPointer) {
	let c = model(child)
	detach(c)
	c.parent = model(parent)
	model(parent).children.append(c)
	relist(from: model(parent))
}
@_cdecl("niRemoveFromParent") func niRemoveFromParent(_ child: UnsafeMutableRawPointer) { detach(model(child)) }
@_cdecl("niBringChildToFront") func niBringChildToFront(_ child: UnsafeMutableRawPointer) {
	let c = model(child)
	guard let parent = c.parent, parent.children.last !== c else { return }
	parent.children.removeAll { $0 === c }
	parent.children.append(c)
	relist(from: parent)
}

@_cdecl("niViewSetTag") func niViewSetTag(_ view: UnsafeMutableRawPointer, _ tag: Int32) { model(view).tag = tag }
@_cdecl("niControlSetTag") func niControlSetTag(_ view: UnsafeMutableRawPointer, _ tag: Int32) { model(view).tag = tag }
@_cdecl("niScrollSetTag") func niScrollSetTag(_ view: UnsafeMutableRawPointer, _ tag: Int32) { model(view).tag = tag }
@_cdecl("niViewSetPressable") func niViewSetPressable(_ view: UnsafeMutableRawPointer) { model(view).place(\.pressable, true) }

@_cdecl("niSetFrame") func niSetFrame(_ view: UnsafeMutableRawPointer, _ x: Float, _ y: Float, _ w: Float, _ h: Float) {
	let frame = CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
	let m = model(view)
	if m.frame == frame { return }
	m.frame = frame
	if m.kind == .image || m.kind == .scroll { m.redraw() }
	if m.whole { relist(from: m) }
	relist(from: m.parent)
}
@_cdecl("niSetTransform") func niSetTransform(_ view: UnsafeMutableRawPointer, _ sx: Float, _ sy: Float, _ tx: Float, _ ty: Float) {
	let m = model(view)
	let scale = CGSize(width: CGFloat(sx), height: CGFloat(sy)), shift = CGSize(width: CGFloat(tx), height: CGFloat(ty))
	m.place(\.scale, scale)
	m.place(\.shift, shift)
}
@_cdecl("niSetRotation") func niSetRotation(_ view: UnsafeMutableRawPointer, _ degrees: Float) { model(view).place(\.degrees, Double(degrees)) }
@_cdecl("niSetBackgroundColor") func niSetBackgroundColor(_ view: UnsafeMutableRawPointer, _ r: Float, _ g: Float, _ b: Float, _ a: Float) { model(view).place(\.background, color(r, g, b, a)) }
@_cdecl("niSetCornerRadius") func niSetCornerRadius(_ view: UnsafeMutableRawPointer, _ radius: Float) { model(view).set(\.radius, CGFloat(radius)) }
@_cdecl("niSetOpacity") func niSetOpacity(_ view: UnsafeMutableRawPointer, _ opacity: Float) { model(view).place(\.opacity, Double(opacity)) }

@_cdecl("niSetText") func niSetText(_ view: UnsafeMutableRawPointer, _ text: UnsafePointer<CChar>?) { model(view).set(\.text, text.map { String(cString: $0) } ?? "") }
@_cdecl("niSetTextColor") func niSetTextColor(_ view: UnsafeMutableRawPointer, _ r: Float, _ g: Float, _ b: Float, _ a: Float) { model(view).set(\.color, color(r, g, b, a)) }
@_cdecl("niSetFont") func niSetFont(_ view: UnsafeMutableRawPointer, _ size: Float, _ bold: Int32) {
	let m = model(view)
	m.set(\.size, CGFloat(size))
	m.set(\.bold, bold != 0)
}

private var measured = CGSize.zero
@_cdecl("niMeasureText") func niMeasureText(_ view: UnsafeMutableRawPointer, _ maxWidth: Float) {
	let m = model(view)
	let text = NSAttributedString(string: m.text, attributes: [.font: m.native])
	let setter = CTFramesetterCreateWithAttributedString(text)
	let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: CGFloat(maxWidth), height: .greatestFiniteMagnitude), nil)
	measured = CGSize(width: fit.width.rounded(.up), height: fit.height.rounded(.up))
}
@_cdecl("niMeasuredW") func niMeasuredW() -> Float { Float(measured.width) }
@_cdecl("niMeasuredH") func niMeasuredH() -> Float { Float(measured.height) }

private func placeInWindow(_ model: Model) -> CGRect {
	var place = model.frame, m = model
	while let parent = m.parent {
		place = place.offsetBy(dx: parent.frame.minX - parent.offset.x, dy: parent.frame.minY - parent.offset.y)
		m = parent
	}
	return place
}

private var place = CGRect.zero
@_cdecl("niMeasureInWindow") func niMeasureInWindow(_ view: UnsafeMutableRawPointer) -> Int32 {
	place = placeInWindow(model(view))
	return 1
}
@_cdecl("niMeasurementX") func niMeasurementX() -> Double { place.minX }
@_cdecl("niMeasurementY") func niMeasurementY() -> Double { place.minY }
@_cdecl("niMeasurementW") func niMeasurementW() -> Double { place.width }
@_cdecl("niMeasurementH") func niMeasurementH() -> Double { place.height }

@_cdecl("niScrollSetContentSize") func niScrollSetContentSize(_ view: UnsafeMutableRawPointer, _ w: Float, _ h: Float) {
	let size = CGSize(width: CGFloat(w), height: CGFloat(h))
	if model(view).contentSize != size {
		model(view).contentSize = size
		model(view).placed &+= 1
		model(view).redraw()
	}
}
@_cdecl("niScrollTo") func niScrollTo(_ view: UnsafeMutableRawPointer, _ x: Float, _ y: Float, _ animated: Int32) { model(view).jump?(CGPoint(x: CGFloat(x), y: CGFloat(y)), animated != 0) }
@_cdecl("niScrollShift") func niScrollShift(_ view: UnsafeMutableRawPointer, _ dx: Float, _ dy: Float) {
	let m = model(view)
	m.jump?(CGPoint(x: m.offset.x + CGFloat(dx), y: m.offset.y + CGFloat(dy)), false)
}
@_cdecl("niScrollOffsetX") func niScrollOffsetX(_ view: UnsafeMutableRawPointer) -> Float { Float(model(view).offset.x) }
@_cdecl("niScrollOffsetY") func niScrollOffsetY(_ view: UnsafeMutableRawPointer) -> Float { Float(model(view).offset.y) }
@_cdecl("niScrollSetOption") func niScrollSetOption(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>) { unwritten("scroll option " + String(cString: name)) }

private var told = Set<String>()
private func unwritten(_ what: String) {
	if told.insert(what).inserted { FileHandle.standardError.write(Data("neon swiftui host: \(what) is not written yet\n".utf8)) }
}

@_cdecl("niImagesLoading") func niImagesLoading() -> Int32 { 0 }
@_cdecl("niSetProp") func niSetProp(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>?) {
	let m = model(view), text = value.map { String(cString: $0) } ?? ""
	switch String(cString: name) {
	case "overflow": m.place(\.clips, text == "hidden")
	case "accessibilityLabel": m.place(\.label, text.isEmpty ? nil : text)
	case "numberOfLines": m.set(\.lines, Int(text).flatMap { $0 > 0 ? $0 : nil })
	case "accessibilityHint": m.set(\.hint, text.isEmpty ? nil : text)
	case "accessibilityRole", "role": m.set(\.header, text == "header")
	case "textAlign": m.set(\.align, text == "center" ? .center : text == "right" ? .trailing : .leading)
	case "source":
		guard text.hasPrefix("data:"), let comma = text.firstIndex(of: ","), let bytes = Data(base64Encoded: String(text[text.index(after: comma)...])),
			let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return unwritten("image source " + text.prefix(24)) }
		m.image = CGImageSourceCreateImageAtIndex(source, 0, nil)
		m.redraw()
	case let other: unwritten("prop " + other)
	}
}

// Planes whose views may be others or stand elsewhere; neonSettle works each out once the program's turn is over.
private var stale: [Model] = []

private func relist(from model: Model?) {
	var m = model
	while let at = m, !at.whole, at.parent != nil { m = at.parent }
	guard let plane = m, plane.leaves != nil, !stale.contains(where: { $0 === plane }) else { return }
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
}

// What shows in the plane, in paint order. A scroller's plane reaches one step past the screen on each side.
private let steps: CGFloat = 4
private func showing(_ plane: Model) -> [Model] {
	let w = plane.frame.width, h = plane.frame.height
	let seen = plane.kind == .scroll ? CGRect(x: (plane.page.x - 1) * w / steps, y: (plane.page.y - 1) * h / steps, width: w + 3 * w / steps, height: h + 3 * h / steps) : .infinite
	var out: [Model] = []
	func walk(_ m: Model, _ x: CGFloat, _ y: CGFloat) {
		let at = CGRect(x: x + m.frame.minX, y: y + m.frame.minY, width: m.frame.width, height: m.frame.height)
		if m.shows, at.intersects(seen) { out.append(m) }
		if !m.whole { for child in m.children { walk(child, at.minX, at.minY) } }
	}
	for m in plane.children { walk(m, 0, 0) }
	return out
}

private func list(_ plane: Model) {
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
			view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: ProposedViewSize(model.frame.size))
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

private extension Model {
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

struct LeafView: View {
	let model: Model

	var body: some View {
		let _ = model.drawn
		turned
	}

	@ViewBuilder private var turned: some View {
		if model.isTurned {
			described
				.scaleEffect(model.scale)
				.rotationEffect(.degrees(model.degrees))
				.opacity(model.opacity)
				.offset(model.shift)
		} else {
			described
		}
	}

	@ViewBuilder private var described: some View {
		if model.label != nil || model.hint != nil || model.header {
			painted
				.accessibilityLabel(Text(verbatim: model.label ?? model.text))
				.accessibilityHint(Text(verbatim: model.hint ?? ""))
				.accessibilityAddTraits(model.header ? .isHeader : [])
		} else {
			painted
		}
	}

	private var outline: RoundedRectangle { RoundedRectangle(cornerRadius: model.radius, style: .circular) }

	@ViewBuilder private var painted: some View {
		switch (model.background, model.clips) {
		case (let color?, _) where !model.whole: outline.fill(color)
		case (nil, false): content
		case (let color?, false): content.background(color, in: outline)
		case (nil, true): content.clipShape(outline)
		case (let color?, true): content.background(color).clipShape(outline)
		}
	}

	@ViewBuilder private var content: some View {
		switch model.kind {
		case .text:
			Text(verbatim: model.text)
				.font(Font(model.native as CTFont))
				.foregroundStyle(model.color)
				.multilineTextAlignment(model.align)
				.lineLimit(model.lines)
				.fixedSize(horizontal: false, vertical: true)
				.frame(maxWidth: model.align == .leading ? nil : .infinity, alignment: Alignment(horizontal: model.align.edge, vertical: .top))
		case .image:
			if let image = model.image {
				Image(decorative: image, scale: 1).resizable().scaledToFill().frame(width: model.frame.width, height: model.frame.height).clipShape(outline)
			}
		case .scroll:
			// A ScrollView draws and takes touches past its frame, up to the edge of the screen.
			ScrollerView(model: model).frame(width: model.frame.width, height: model.frame.height).clipped().contentShape(Rectangle())
		case .view where model.pressable:
			Button { touch(2) } label: { Plane(model: model).contentShape(Rectangle()) }
				.buttonStyle(PressStyle { touch($0 ? 0 : 1) })
		case .view:
			if model.whole { Plane(model: model) } else { Color.clear }
		}
	}

	private func touch(_ phase: Int32) {
		let place = placeInWindow(model)
		neonTouch(model.tag, phase, Float(place.midX), Float(place.midY))
	}
}

private extension TextAlignment {
	var edge: HorizontalAlignment { self == .center ? .center : self == .trailing ? .trailing : .leading }
}

struct PressStyle: ButtonStyle {
	let changed: (Bool) -> Void
	func makeBody(configuration: Configuration) -> some View {
		configuration.label.onChange(of: configuration.isPressed) { _, down in changed(down) }
	}
}

struct ScrollerView: View {
	let model: Model
	@State private var position = ScrollPosition()

	var body: some View {
		let _ = model.drawn
		let size = model.frame.size
		ScrollView(axes) { Plane(model: model) }
		.scrollPosition($position)
		.onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { _, offset in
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

	private var axes: Axis.Set { model.contentSize.width > model.frame.width + 0.5 ? (model.contentSize.height > model.frame.height + 0.5 ? [.horizontal, .vertical] : .horizontal) : .vertical }

	private func scrolled(_ phase: Int32) {
		neonScrolled(model.tag, phase, Float(model.offset.x), Float(model.offset.y), Float(model.frame.width), Float(model.frame.height), Float(model.contentSize.width), Float(model.contentSize.height))
	}
}

// The program's window. It fills the screen and tells the program what the system covers of it.
public struct NeonWindow: View {
	@State private var root: Model?
	public init() {}

	public var body: some View {
		ZStack(alignment: .topLeading) { if let root { Plane(model: root) } }
			.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
			.ignoresSafeArea()
			// Outside ignoresSafeArea, inside which every inset reads as zero.
			.background { GeometryReader { screen in Color.clear.onAppear { show(screen) }.onChange(of: Shape(screen)) { show(screen) } } }
			.background { FrameClock() }
	}

	private struct Shape: Equatable {
		let size: CGSize, insets: EdgeInsets
		init(_ screen: GeometryProxy) { (size, insets) = (screen.size, screen.safeAreaInsets) }
	}

	private func show(_ screen: GeometryProxy) {
		let edges = screen.safeAreaInsets
		let size = CGSize(width: screen.size.width + edges.leading + edges.trailing, height: screen.size.height + edges.top + edges.bottom)
		neonSafeArea(Float(edges.top), Float(edges.trailing), Float(edges.bottom), Float(edges.leading))
		if let root {
			root.frame.size = size
			root.placed &+= 1
			return neonResize(Float(size.width), Float(size.height))
		}
		let made = Model(.view)
		made.frame.size = size
		MsMain()
		neonMount(Unmanaged.passRetained(made).toOpaque(), Float(size.width), Float(size.height))
		root = made
	}
}

// Ticks only while the program waits for a frame.
@Observable private final class FrameRequest { var wanted = false }
private let frames = FrameRequest()
@_cdecl("niRequestFrame") func niRequestFrame() -> Int32 {
	if !frames.wanted { frames.wanted = true }
	return 1
}

private struct FrameClock: View {
	var body: some View {
		TimelineView(.animation(paused: !frames.wanted)) { time in
			Color.clear.onChange(of: time.date) {
				guard frames.wanted else { return }
				frames.wanted = false
				neonFrame(time.date.timeIntervalSinceNow * 1000)
			}
		}
	}
}
