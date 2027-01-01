import CoreText
import SwiftUI

func model(_ view: UnsafeMutableRawPointer) -> Model { Unmanaged<Model>.fromOpaque(view).takeUnretainedValue() }
func made(_ kind: ModelKind) -> UnsafeMutableRawPointer { Unmanaged.passRetained(Model(kind)).toOpaque() }
func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a)) }

@_cdecl("niViewCreate") func niViewCreate() -> UnsafeMutableRawPointer { made(.view) }
@_cdecl("niTextCreate") func niTextCreate() -> UnsafeMutableRawPointer { made(.text) }
@_cdecl("niImageCreate") func niImageCreate() -> UnsafeMutableRawPointer { made(.image) }
@_cdecl("niScrollCreate") func niScrollCreate() -> UnsafeMutableRawPointer { made(.scroll) }
@_cdecl("niInputCreate") func niInputCreate() -> UnsafeMutableRawPointer { madeInput(false) }
@_cdecl("niTextAreaCreate") func niTextAreaCreate() -> UnsafeMutableRawPointer { madeInput(true) }
@_cdecl("niSwitchCreate") func niSwitchCreate() -> UnsafeMutableRawPointer { made(.toggle) }
@_cdecl("niSvgCreate") func niSvgCreate() -> UnsafeMutableRawPointer { made(.svg) }
#if !os(macOS)
@_cdecl("niIndicatorCreate") func niIndicatorCreate() -> UnsafeMutableRawPointer { made(.spinner) }
#endif
@_cdecl("niModalCreate") func niModalCreate() -> UnsafeMutableRawPointer {
	let m = Model(.view)
	m.modal = Modal()
	#if !os(watchOS)
	m.isMoved = true
	#endif
	return Unmanaged.passRetained(m).toOpaque()
}
@_cdecl("niViewRelease") func niViewRelease(_ view: UnsafeMutableRawPointer) {
	#if !os(watchOS)
	if let foreign = model(view).foreign {
		neonForeignRelease(foreign)
		foreigns.removeAll { $0 === model(view) }
	}
	model(view).inside = nil
	model(view).mover = nil
	model(view).scroller = nil
	#endif
	release(model(view))
	detach(model(view))
	// Its scroller may still be on the screen for a moment, and its tag goes to another node.
	model(view).tag = 0
	Unmanaged<Model>.fromOpaque(view).release()
}

func detach(_ child: Model) {
	relist(from: child.parent)
	if let parent = child.parent { parent.children.remove(at: parent.children.firstIndex { $0 === child }!) }
	child.parent = nil
}

@_cdecl("niAddChild") func niAddChild(_ parent: UnsafeMutableRawPointer, _ child: UnsafeMutableRawPointer) {
	let c = model(child)
	detach(c)
	c.parent = model(parent)
	model(parent).children.append(c)
	c.tellInput()
	relist(from: model(parent))
}
@_cdecl("niRemoveFromParent") func niRemoveFromParent(_ child: UnsafeMutableRawPointer) { detach(model(child)) }
@_cdecl("niBringChildToFront") func niBringChildToFront(_ child: UnsafeMutableRawPointer) {
	let c = model(child)
	guard let parent = c.parent, parent.children.last !== c else { return }
	// A list that mounts brings each of its rows to the front in turn, so the next one is the first here.
	parent.children.remove(at: parent.children.firstIndex { $0 === c }!)
	parent.children.append(c)
	relist(from: parent)
}

@_cdecl("niViewSetTag") func niViewSetTag(_ view: UnsafeMutableRawPointer, _ tag: Int32) {
	model(view).tag = tag
	#if !os(watchOS)
	if let foreign = model(view).foreign { neonForeignTag(foreign, tag) }
	#endif
}
@_cdecl("niControlSetTag") func niControlSetTag(_ view: UnsafeMutableRawPointer, _ tag: Int32) { niViewSetTag(view, tag) }
@_cdecl("niScrollSetTag") func niScrollSetTag(_ view: UnsafeMutableRawPointer, _ tag: Int32) { model(view).tag = tag }
@_cdecl("niViewSetPressable") func niViewSetPressable(_ view: UnsafeMutableRawPointer) { model(view).place(\.pressable, true) }

@_cdecl("niSetFrame") func niSetFrame(_ view: UnsafeMutableRawPointer, _ x: Float, _ y: Float, _ w: Float, _ h: Float) {
	let frame = CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
	let m = model(view)
	if m.frame == frame { return }
	let grew = m.frame.size != frame.size
	m.frame = frame
	if m.kind == .image || m.kind == .scroll || m.kind == .input || m.kind == .foreign || !m.gradients.isEmpty { m.redraw() }
	#if os(iOS)
	if m.kind == .accessory { m.foreign?.bounds.size = frame.size }
	#endif
	if m.whole, grew { relist(from: m) }
	relist(from: m.parent)
}
@_cdecl("niSetTransform") func niSetTransform(_ view: UnsafeMutableRawPointer, _ sx: Float, _ sy: Float, _ tx: Float, _ ty: Float) {
	let m = model(view)
	let scale = CGSize(width: CGFloat(sx), height: CGFloat(sy)), shift = CGSize(width: CGFloat(tx), height: CGFloat(ty))
	m.turn(\.scale, scale)
	m.shift(by: shift)
}
@_cdecl("niSetRotation") func niSetRotation(_ view: UnsafeMutableRawPointer, _ degrees: Float) { model(view).turn(\.degrees, Double(degrees)) }
@_cdecl("niSetBackgroundColor") func niSetBackgroundColor(_ view: UnsafeMutableRawPointer, _ r: Float, _ g: Float, _ b: Float, _ a: Float) {
	// An InputAccessoryView paints its own, above the keyboard.
	if model(view).kind != .accessory { model(view).place(\.background, color(r, g, b, a)) }
}
@_cdecl("niSetCornerRadius") func niSetCornerRadius(_ view: UnsafeMutableRawPointer, _ radius: Float) { model(view).set(\.radius, CGFloat(radius)) }
@_cdecl("niSetOpacity") func niSetOpacity(_ view: UnsafeMutableRawPointer, _ opacity: Float) { model(view).turn(\.opacity, Double(opacity)) }

@_cdecl("niSetText") func niSetText(_ view: UnsafeMutableRawPointer, _ text: UnsafePointer<CChar>?) {
	let m = model(view)
	if !m.runs.isEmpty { (m.runs, m.spans) = ([], "") ; m.redraw() }
	m.set(\.text, text.map { String(cString: $0) } ?? "")
}
@_cdecl("niSetTextColor") func niSetTextColor(_ view: UnsafeMutableRawPointer, _ r: Float, _ g: Float, _ b: Float, _ a: Float) {
	model(view).set(\.color, color(r, g, b, a))
	if model(view).kind == .input { letter(model(view)) }
}
@_cdecl("niSetFont") func niSetFont(_ view: UnsafeMutableRawPointer, _ size: Float, _ bold: Int32) {
	let m = model(view)
	m.set(\.size, CGFloat(size))
	m.set(\.bold, bold != 0)
	if m.kind == .input { letter(m) }
}

// Its corners through every transform and scroll above it, as a box along the window's edges; nil outside a window.
func placeInWindow(_ model: Model) -> CGRect? {
	var place = model.toParent(CGRect(origin: .zero, size: model.frame.size)), m = model
	while let parent = m.parent {
		#if os(iOS)
		if let above = (parent.inside as? UIViewController)?.view { return above.convert(place, to: nil) }
		#endif
		if parent.parent == nil { return parent.isRoot ? place : nil }
		place = parent.toParent(place.offsetBy(dx: -parent.offset.x, dy: -parent.offset.y))
		m = parent
	}
	return m.isRoot ? CGRect(origin: .zero, size: m.frame.size) : nil
}

var place = CGRect.zero
@_cdecl("niMeasureInWindow") func niMeasureInWindow(_ view: UnsafeMutableRawPointer) -> Int32 {
	let found = placeInWindow(model(view))
	place = found ?? .zero
	return found == nil ? -1 : 1
}
@_cdecl("niMeasurementX") func niMeasurementX() -> Double { place.minX }
@_cdecl("niMeasurementY") func niMeasurementY() -> Double { place.minY }
@_cdecl("niMeasurementW") func niMeasurementW() -> Double { place.width }
@_cdecl("niMeasurementH") func niMeasurementH() -> Double { place.height }

var told = Set<String>()
func unwritten(_ what: String) {
	if told.insert(what).inserted { FileHandle.standardError.write(Data("neon swiftui host: \(what) is not written yet\n".utf8)) }
}

private let empty = strdup("")!
@_cdecl("niSetProp") func niSetProp(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>?) {
	let m = model(view), text = value.map { String(cString: $0) } ?? ""
	let prop = String(cString: name)
	if spokenProps.contains(prop) { return m.speak(prop, text) }
	if m.kind == .input, setField(m, prop, text) { return }
	if let widget = m.widget, setWidget(m, widget, prop, text) { return }
	switch prop {
	case "overflow": m.place(\.clips, text == "hidden")
	case "backgroundImage": m.place(\.gradients, shades(text))
	case "numberOfLines": m.set(\.lines, Int(text).flatMap { $0 > 0 ? $0 : nil })
	case "hitSlop":
		let side = fourSides(text)
		m.slop = side.map { EdgeInsets(top: $0[0], leading: $0[1], bottom: $0[2], trailing: $0[3]) } ?? EdgeInsets()
	#if !os(watchOS)
	case _ where m.foreign != nil: neonForeignProp(m.foreign!, name, value ?? UnsafePointer(empty))
	#endif
	case "ellipsizeMode": m.set(\.ellipsis, text)
	case "fontFamily":
		m.set(\.family, text)
		if !m.spans.isEmpty { setSpans(m, m.spans) }
	case "textSpans": setSpans(m, text)
	case "textAlign": m.set(\.aligned, text)
	case "writingDirection": m.set(\.direction, text == "rtl" ? .rightToLeft : text == "ltr" ? .leftToRight : .natural)
	case "displayList" where m.kind == .svg: m.set(\.displayList, text.isEmpty ? [] : text.components(separatedBy: " "))
	case "source": load(m, text)
	case "resizeMode": m.set(\.resizes, text)
	case "blurRadius": m.set(\.blur, CGFloat(Double(text) ?? 0))
	case "animationType" where m.modal != nil: m.modal?.arrives = text
	#if os(iOS)
	case "statusBarStyle": NeonController.style = text == "light-content" ? .lightContent : text == "dark-content" ? .darkContent : .default
	case "statusBarHidden": NeonController.hidesBar = text == "true"
	#endif
	// UIKit's and AppKit's hosts have nothing for these either.
	case "accessibilityLiveRegion", "accessibilityLabelledBy", "importantForAccessibility", "focusable", "nativeID", "androidRipple", "class": break
	case _ where prop.hasPrefix("statusBar"): break
	default: unwritten("prop " + prop)
	}
}

func fourSides(_ text: String) -> [Double]? {
	let side = text.split(separator: ",").compactMap { Double($0) }
	return side.count == 4 ? side : nil
}

func setWidget(_ m: Model, _ widget: Widget, _ name: String, _ text: String) -> Bool {
	switch name {
	case "value": widget.on = text == "true"
	case "disabled": widget.enabled = text != "true"
	case "trackColorOn", "color": widget.tint = cssColor(text)
	case "trackColorOff": widget.offTint = cssColor(text)
	case "animating": widget.spins = text != "false"
	case "hidesWhenStopped": widget.staysWhenStopped = text == "false"
	case "thumbColor": widget.thumb = cssColor(text)
	default: return false
	}
	m.redraw()
	return true
}

func cssColor(_ css: String) -> Color? {
	guard css.hasPrefix("#") else { return nil }
	var hex = String(css.dropFirst())
	if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
	if hex.count == 6 { hex += "ff" }
	guard hex.count == 8, let rgba = UInt32(hex, radix: 16) else { return nil }
	func part(_ shift: UInt32) -> Double { Double((rgba >> shift) & 255) / 255 }
	return Color(.sRGB, red: part(24), green: part(16), blue: part(8), opacity: part(0))
}
