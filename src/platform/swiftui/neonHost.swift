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

enum ModelKind { case view, text, image, scroll, input }

final class Picture {
	let pixels: CGImage, orientation: Image.Orientation
	init?(_ file: Data) {
		guard let source = CGImageSourceCreateWithData(file as CFData, nil), let pixels = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
		let kept = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
		self.pixels = pixels
		orientation = switch (kept?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) {
		case .upMirrored: .upMirrored
		case .down: .down
		case .downMirrored: .downMirrored
		case .left: .left
		case .leftMirrored: .leftMirrored
		case .right: .right
		case .rightMirrored: .rightMirrored
		default: .up
		}
	}
	var size: CGSize {
		switch orientation {
		case .left, .leftMirrored, .right, .rightMirrored: CGSize(width: pixels.height, height: pixels.width)
		default: CGSize(width: pixels.width, height: pixels.height)
		}
	}
}

// What only a TextInput has.
final class Field {
	let multiline: Bool
	var placeholder = ""
	var placeholderColor = Color.gray
	var editable = true
	var secure = false
	var keyboard = ""
	var returnKey = ""
	var corrects: Bool?
	var capitalize = ""
	var blursOnSubmit: Bool
	var maxLength: Int?
	var insets = EdgeInsets()
	var selection: TextSelection?
	var toldSelection = ""
	// A text the limit refused, shown for one update: SwiftUI writes a field again only when its value differs from the last.
	var refused: String?
	// The focus asked for before SwiftUI has made the view.
	var wanted = false
	var focus: ((Bool) -> Void)?
	init(multiline: Bool) { (self.multiline, blursOnSubmit) = (multiline, !multiline) }
}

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
	@ObservationIgnored var image: Picture?
	@ObservationIgnored var source = ""
	@ObservationIgnored var resizes = "cover"
	@ObservationIgnored var blur: CGFloat = 0
	@ObservationIgnored var field: Field?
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
private func madeInput(_ field: Field) -> UnsafeMutableRawPointer {
	let input = Model(.input)
	input.field = field
	return Unmanaged.passRetained(input).toOpaque()
}
private func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a)) }

@_cdecl("niViewCreate") func niViewCreate() -> UnsafeMutableRawPointer { made(.view) }
@_cdecl("niTextCreate") func niTextCreate() -> UnsafeMutableRawPointer { made(.text) }
@_cdecl("niImageCreate") func niImageCreate() -> UnsafeMutableRawPointer { made(.image) }
@_cdecl("niScrollCreate") func niScrollCreate() -> UnsafeMutableRawPointer { made(.scroll) }
@_cdecl("niInputCreate") func niInputCreate() -> UnsafeMutableRawPointer { madeInput(Field(multiline: false)) }
@_cdecl("niTextAreaCreate") func niTextAreaCreate() -> UnsafeMutableRawPointer { madeInput(Field(multiline: true)) }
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
	if m.kind == .image || m.kind == .scroll || m.kind == .input { m.redraw() }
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
	guard let field = m.field else { return measured = fit(m.text, m.native, CGFloat(maxWidth)) }
	let sides = field.insets.leading + field.insets.trailing, ends = field.insets.top + field.insets.bottom
	// Core Text gives no line to an empty text or after a last line break, where the caret stands.
	let text = !field.multiline ? " " : m.text.isEmpty || m.text.hasSuffix("\n") ? m.text + " " : m.text
	measured = CGSize(width: CGFloat(maxWidth), height: fit(text, m.native, max(0, CGFloat(maxWidth) - sides)).height + ends)
}
private func fit(_ text: String, _ font: NativeFont, _ width: CGFloat) -> CGSize {
	let setter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
	let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
	return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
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

private let pictures = NSCache<NSString, Picture>()
private var loading: Int32 = 0
@_cdecl("niImagesLoading") func niImagesLoading() -> Int32 { loading }

// Tells the program of each picture or failure in a later turn, as the UIKit host does.
private func load(_ m: Model, _ source: String) {
	if source == m.source { return }
	m.source = source
	m.image = nil
	m.redraw()
	if source.isEmpty { return }
	func show(_ picture: Picture?, _ failure: String) {
		guard m.source == source else { return }
		m.image = picture
		m.redraw()
		neonControl(m.tag, picture == nil ? 6 : 5, failure, Float(picture?.size.width ?? 0), Float(picture?.size.height ?? 0))
	}
	if let kept = pictures.object(forKey: source as NSString) {
		m.image = kept
		return DispatchQueue.main.async { show(kept, "") }
	}
	guard let url = URL(string: source) else { return DispatchQueue.main.async { show(nil, "malformed URI") } }
	loading += 1
	URLSession.shared.dataTask(with: url) { file, response, error in
		let picture = file.flatMap(Picture.init), status = (response as? HTTPURLResponse)?.statusCode ?? 200
		let failure = error?.localizedDescription ?? (200..<300 ~= status ? picture == nil ? "cannot decode image" : "" : "HTTP \(status)")
		DispatchQueue.main.async {
			loading -= 1
			if failure.isEmpty, let picture { pictures.setObject(picture, forKey: source as NSString) }
			show(failure.isEmpty ? picture : nil, failure)
		}
	}.resume()
}


@_cdecl("niSetProp") func niSetProp(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>?) {
	let m = model(view), text = value.map { String(cString: $0) } ?? ""
	if let field = m.field, setField(m, field, String(cString: name), text) { return }
	switch String(cString: name) {
	case "overflow": m.place(\.clips, text == "hidden")
	case "accessibilityLabel": m.place(\.label, text.isEmpty ? nil : text)
	case "numberOfLines": m.set(\.lines, Int(text).flatMap { $0 > 0 ? $0 : nil })
	case "accessibilityHint": m.set(\.hint, text.isEmpty ? nil : text)
	case "accessibilityRole", "role": m.set(\.header, text == "header")
	case "textAlign": m.set(\.align, text == "center" ? .center : text == "right" ? .trailing : .leading)
	case "source": load(m, text)
	case "resizeMode": m.set(\.resizes, text)
	case "blurRadius": m.set(\.blur, CGFloat(Double(text) ?? 0))
	case let other: unwritten("prop " + other)
	}
}

private func setField(_ m: Model, _ field: Field, _ name: String, _ text: String) -> Bool {
	switch name {
	case "value": if m.text != text { m.write(text) }
	case "defaultValue": if m.text.isEmpty { m.write(text) }
	case "placeholder": field.placeholder = text
	case "placeholderTextColor": field.placeholderColor = cssColor(text) ?? .gray
	case "editable": field.editable = text != "false"
	case "secureTextEntry": field.secure = text == "true"
	case "keyboardType": field.keyboard = text
	case "returnKeyType": field.returnKey = text
	case "autoCorrect": field.corrects = text.isEmpty ? nil : text == "true"
	case "autoCapitalize": field.capitalize = text
	case "blurOnSubmit": field.blursOnSubmit = text.isEmpty ? !field.multiline : text == "true"
	case "maxLength": field.maxLength = Int(text)
	case "autoFocus": if text == "true" { focus(m, true) }
	case "multiline": break
	case "textInsets":
		let side = text.split(separator: ",").compactMap { Double($0) }
		guard side.count == 4 else { return false }
		field.insets = EdgeInsets(top: side[1], leading: side[0], bottom: side[3], trailing: side[2])
	case "selection":
		#if os(watchOS)
		return false
		#else
		let ends = text.split(separator: ",").compactMap { Int($0) }
		guard ends.count == 2 else { return false }
		let units = m.text.utf16
		let from = units.index(units.startIndex, offsetBy: max(0, ends[0]), limitedBy: units.endIndex) ?? units.endIndex
		let to = units.index(units.startIndex, offsetBy: max(0, ends[1]), limitedBy: units.endIndex) ?? units.endIndex
		field.selection = from < to ? TextSelection(range: from..<to) : TextSelection(insertionPoint: from)
		field.toldSelection = selected(m, field) ?? ""
		#endif
	default: return false
	}
	m.redraw()
	return true
}

private func cssColor(_ css: String) -> Color? {
	guard css.hasPrefix("#") else { return nil }
	var hex = String(css.dropFirst())
	if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
	if hex.count == 6 { hex += "ff" }
	guard hex.count == 8, let rgba = UInt32(hex, radix: 16) else { return nil }
	func part(_ shift: UInt32) -> Double { Double((rgba >> shift) & 255) / 255 }
	return Color(.sRGB, red: part(24), green: part(16), blue: part(8), opacity: part(0))
}

@_cdecl("niSetFocused") func niSetFocused(_ view: UnsafeMutableRawPointer, _ focused: Int32) { focus(model(view), focused != 0) }
private func focus(_ m: Model, _ focused: Bool) {
	guard let field = m.field else { return }
	if let act = field.focus { act(focused) } else { field.wanted = focused }
}

// The input being typed in. It stays in its plane when it scrolls away, or the keyboard would close under it.
private weak var typing: Model?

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
	var out: [Model] = [], kept: [Model] = [], above = typing
	while let m = above { kept.append(m); above = m.parent }
	func walk(_ m: Model, _ x: CGFloat, _ y: CGFloat) {
		let at = CGRect(x: x + m.frame.minX, y: y + m.frame.minY, width: m.frame.width, height: m.frame.height)
		if m.shows, at.intersects(seen) || kept.contains(where: { $0 === m }) { out.append(m) }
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
				.accessibilityLabel(Text(verbatim: model.label ?? model.field?.placeholder ?? model.text))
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

	// One view in every case: Placed pairs the views with the models in order, so an empty one would shift all after it.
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
			if let picture = model.image {
				resized(Image(decorative: picture.pixels, scale: 1, orientation: picture.orientation))
					.blur(radius: model.blur, opaque: model.blur > 0)
					.frame(width: model.frame.width, height: model.frame.height)
					.clipShape(outline)
					.contentShape(outline)
			} else {
				Color.clear
			}
		case .scroll:
			// A ScrollView draws and takes touches past its frame, up to the edge of the screen.
			ScrollerView(model: model).frame(width: model.frame.width, height: model.frame.height).clipped().contentShape(Rectangle())
		case .input:
			FieldView(model: model, field: model.field!)
		case .view where model.pressable:
			Button { touch(2) } label: { Plane(model: model).contentShape(Rectangle()) }
				.buttonStyle(PressStyle { touch($0 ? 0 : 1) })
		case .view:
			if model.whole { Plane(model: model) } else { Color.clear }
		}
	}

	@ViewBuilder private func resized(_ image: Image) -> some View {
		switch model.resizes {
		case "contain": image.resizable().scaledToFit()
		case "stretch": image.resizable()
		case "repeat": image.resizable(resizingMode: .tile)
		case "center": image
		default: image.resizable().scaledToFill()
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

private extension Model {
	func write(_ text: String) {
		self.text = text
		field?.selection = nil
		redraw()
	}

	func tell(_ phase: Int32, _ value: String) { neonControl(tag, phase, value, 0, 0) }
}

// Offsets in UTF-16, as every Apple host counts them.
private func selected(_ m: Model, _ field: Field) -> String? {
	guard case .selection(let range)? = field.selection?.indices, range.upperBound <= m.text.endIndex else { return nil }
	return "\(range.lowerBound.utf16Offset(in: m.text)),\(range.upperBound.utf16Offset(in: m.text))"
}

struct FieldView: View {
	let model: Model
	let field: Field
	@FocusState private var focused: Bool

	var body: some View {
		let _ = model.drawn
		placed
			.autocorrectionDisabled(field.corrects == false)
			.submitLabel(returnKey)
			.focused($focused)
			.onSubmit(submit)
			.disabled(!field.editable)
			.onChange(of: focused) { _, now in
				// SwiftUI may tell the new field before the old one; the program hears a blur first, as from UIKit.
				if now == (typing === model) { return }
				if let left = typing {
					typing = nil
					relist(from: left.parent)
					left.tell(2, left.text)
				}
				guard now else { return }
				typing = model
				model.tell(1, model.text)
				tellSelection()
			}
			.onAppear {
				field.focus = { focused = $0 }
				if field.wanted {
					field.wanted = false
					DispatchQueue.main.async { focused = true }
				}
			}
			.onDisappear { field.focus = nil }
	}

	#if os(watchOS)
	// A watch types on a screen of its own and draws a field as a button wider than its text, in every style. That button
	// lies unseen over the text, where it takes the tap.
	private var placed: some View {
		inFrame(written.accessibilityHidden(true))
			.overlay { entry.textInputAutocapitalization(capitals).textFieldStyle(.plain).foregroundStyle(.clear).opacity(0.02).frame(width: model.frame.width, height: model.frame.height).clipped().contentShape(Rectangle()) }
	}

	private var written: some View {
		let empty = model.text.isEmpty
		let text = empty ? field.placeholder : field.secure ? String(repeating: "\u{2022}", count: model.text.count) : model.text
		return lettered(Text(verbatim: text).foregroundStyle(empty ? field.placeholderColor : model.color)).lineLimit(field.multiline ? nil : 1)
	}
	#else
	private var placed: some View {
		inFrame(lettered(styled.textFieldStyle(.plain)).foregroundStyle(model.color)).contentShape(Rectangle()).onTapGesture { focused = true }
	}

	private var styled: some View {
		#if os(iOS)
		entry.keyboardType(keyboard).textInputAutocapitalization(capitals)
		#else
		entry
		#endif
	}
	#endif

	private func lettered(_ view: some View) -> some View { view.font(Font(model.native as CTFont)).multilineTextAlignment(model.align) }

	private func inFrame(_ view: some View) -> some View {
		view.frame(maxWidth: .infinity, alignment: Alignment(horizontal: model.align.edge, vertical: .center))
			.padding(field.insets)
			.frame(width: model.frame.width, height: model.frame.height, alignment: field.multiline ? .top : .center)
	}

	@ViewBuilder private var entry: some View {
		let text = Binding(get: { field.refused ?? model.text }, set: typed)
		#if os(watchOS)
		let prompt = Text(verbatim: "")
		#else
		let prompt = Text(verbatim: field.placeholder).foregroundStyle(field.placeholderColor)
		#endif
		if field.secure {
			SecureField(text: text, prompt: prompt) { EmptyView() }
		} else {
			#if os(watchOS)
			TextField(text: text, prompt: prompt, axis: field.multiline ? .vertical : .horizontal) { EmptyView() }
			#else
			TextField(text: text, selection: Binding(get: { field.selection }, set: select), prompt: prompt, axis: field.multiline ? .vertical : .horizontal) { EmptyView() }
			#endif
		}
	}

	private func typed(_ text: String) {
		if text == model.text { return }
		model.redraw()
		if field.multiline, field.blursOnSubmit, text.count == model.text.count + 1, text.filter(\.isNewline).count > model.text.filter(\.isNewline).count {
			submit()
			focused = false
			return
		}
		if let most = field.maxLength, text.utf16.count > most, text.utf16.count > model.text.utf16.count {
			field.refused = text
			DispatchQueue.main.async {
				field.refused = nil
				model.redraw()
			}
			return
		}
		model.text = text
		model.tell(0, text)
		tellSelection()
	}

	private func select(_ selection: TextSelection?) {
		field.selection = selection
		tellSelection()
	}

	private func tellSelection() {
		guard typing === model, let now = selected(model, field), now != field.toldSelection else { return }
		field.toldSelection = now
		model.tell(9, now)
	}

	// SwiftUI takes the focus from a field of one line once this returns.
	private func submit() {
		model.tell(3, model.text)
		if !field.blursOnSubmit { focused = true }
	}

	private var returnKey: SubmitLabel {
		switch field.returnKey {
		case "go": .go
		case "next": .next
		case "search": .search
		case "send": .send
		case "done": .done
		default: field.multiline ? .return : .done
		}
	}

	#if !os(macOS)
	private var capitals: TextInputAutocapitalization {
		switch field.capitalize {
		case "none": .never
		case "words": .words
		case "characters": .characters
		default: .sentences
		}
	}
	#endif

	#if os(iOS)
	private var keyboard: UIKeyboardType {
		switch field.keyboard {
		case "numeric", "number-pad": .numberPad
		case "decimal-pad": .decimalPad
		case "phone-pad": .phonePad
		case "email-address": .emailAddress
		case "url": .URL
		default: .default
		}
	}
	#endif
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
			.background { GeometryReader { screen in Color.clear.onAppear { show(screen) }.onChange(of: Shape(screen)) { show(screen) } }.ignoresSafeArea(.keyboard) }
			.background { FrameClock() }
			#if os(iOS)
			.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
				guard let root, let keys = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
				neonKeyboard(Float(max(0, root.frame.height - keys.minY)))
			}
			#endif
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
