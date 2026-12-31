import CoreText
import SwiftUI

func model(_ view: UnsafeMutableRawPointer) -> Model { Unmanaged<Model>.fromOpaque(view).takeUnretainedValue() }
func made(_ kind: ModelKind) -> UnsafeMutableRawPointer { Unmanaged.passRetained(Model(kind)).toOpaque() }
func madeInput(_ field: Field) -> UnsafeMutableRawPointer {
	let input = Model(.input)
	input.field = field
	return Unmanaged.passRetained(input).toOpaque()
}
func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a)) }

@_cdecl("niViewCreate") func niViewCreate() -> UnsafeMutableRawPointer { made(.view) }
@_cdecl("niTextCreate") func niTextCreate() -> UnsafeMutableRawPointer { made(.text) }
@_cdecl("niImageCreate") func niImageCreate() -> UnsafeMutableRawPointer { made(.image) }
@_cdecl("niScrollCreate") func niScrollCreate() -> UnsafeMutableRawPointer { made(.scroll) }
@_cdecl("niInputCreate") func niInputCreate() -> UnsafeMutableRawPointer { madeInput(Field(multiline: false)) }
@_cdecl("niTextAreaCreate") func niTextAreaCreate() -> UnsafeMutableRawPointer { madeInput(Field(multiline: true)) }
@_cdecl("niSwitchCreate") func niSwitchCreate() -> UnsafeMutableRawPointer { made(.toggle) }
@_cdecl("niIndicatorCreate") func niIndicatorCreate() -> UnsafeMutableRawPointer { made(.spinner) }
@_cdecl("niModalCreate") func niModalCreate() -> UnsafeMutableRawPointer {
	let m = Model(.view)
	m.modal = Modal()
	return Unmanaged.passRetained(m).toOpaque()
}
@_cdecl("niViewRelease") func niViewRelease(_ view: UnsafeMutableRawPointer) {
	#if !os(watchOS)
	if let foreign = model(view).foreign { neonForeignRelease(foreign) }
	#endif
	detach(model(view))
	Unmanaged<Model>.fromOpaque(view).release()
}

func detach(_ child: Model) {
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

@_cdecl("niSetText") func niSetText(_ view: UnsafeMutableRawPointer, _ text: UnsafePointer<CChar>?) {
	let m = model(view)
	if !m.runs.isEmpty { (m.runs, m.spans) = ([], "") ; m.redraw() }
	m.set(\.text, text.map { String(cString: $0) } ?? "")
}
@_cdecl("niSetTextColor") func niSetTextColor(_ view: UnsafeMutableRawPointer, _ r: Float, _ g: Float, _ b: Float, _ a: Float) { model(view).set(\.color, color(r, g, b, a)) }
@_cdecl("niSetFont") func niSetFont(_ view: UnsafeMutableRawPointer, _ size: Float, _ bold: Int32) {
	let m = model(view)
	m.set(\.size, CGFloat(size))
	m.set(\.bold, bold != 0)
}

var measured = CGSize.zero
@_cdecl("niMeasureText") func niMeasureText(_ view: UnsafeMutableRawPointer, _ maxWidth: Float) {
	let m = model(view)
	if m.kind == .toggle { return measured = MainActor.assumeIsolated { switchSize } }
	guard let field = m.field else { return measured = fit(m.lettered, CGFloat(maxWidth), m.lines) }
	let sides = field.insets.leading + field.insets.trailing, ends = field.insets.top + field.insets.bottom
	// Core Text gives no line to an empty text or after a last line break, where the caret stands.
	let text = !field.multiline ? " " : m.text.isEmpty || m.text.hasSuffix("\n") ? m.text + " " : m.text
	measured = CGSize(width: CGFloat(maxWidth), height: fit(NSAttributedString(string: text, attributes: [.font: m.native]), max(0, CGFloat(maxWidth) - sides), nil).height + ends)
}
extension Model {
	var lettered: NSAttributedString {
		if runs.isEmpty { return NSAttributedString(string: text, attributes: [.font: native]) }
		let all = NSMutableAttributedString()
		for run in runs { all.append(NSAttributedString(string: run.text, attributes: [.font: run.font])) }
		return all
	}
}
// SwiftUI has no measure outside a layout but the renderer's. An iPhone's switch draws 2 points past what SwiftUI lays out.
@MainActor let switchSize: CGSize = {
	#if os(iOS)
	return UISwitch().sizeThatFits(.zero)
	#else
	var size = CGSize.zero
	ImageRenderer(content: Toggle(isOn: .constant(true)) { EmptyView() }.labelsHidden().toggleStyle(.switch).fixedSize()).render { made, _ in size = made }
	return size
	#endif
}()
func fit(_ text: NSAttributedString, _ width: CGFloat, _ lines: Int?) -> CGSize {
	let setter = CTFramesetterCreateWithAttributedString(text)
	var shown = CFRange()
	if let lines {
		let whole = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 1e6), transform: nil), nil)
		let all = CTFrameGetLines(whole) as! [CTLine]
		if all.count > lines {
			let last = CTLineGetStringRange(all[lines - 1])
			shown.length = last.location + last.length
		}
	}
	let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, shown, nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
	return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
}
@_cdecl("niMeasuredW") func niMeasuredW() -> Float { Float(measured.width) }
@_cdecl("niMeasuredH") func niMeasuredH() -> Float { Float(measured.height) }

// Its corners through every transform and scroll above it, as a box along the window's edges; nil outside a window.
func placeInWindow(_ model: Model) -> CGRect? {
	var place = model.toParent(CGRect(origin: .zero, size: model.frame.size)), m = model
	while let parent = m.parent {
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
@_cdecl("niScrollSetOption") func niScrollSetOption(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>) {
	let m = model(view), text = String(cString: value), on = text == "true"
	guard let scroll = m.scroll else { return }
	switch String(cString: name) {
	case "horizontal": scroll.horizontal = on
	case "scrollEnabled": scroll.enabled = text != "false"
	case "showsHorizontalScrollIndicator": scroll.showsHorizontal = text != "false"
	case "showsVerticalScrollIndicator": scroll.showsVertical = text != "false"
	case "pagingEnabled": scroll.pages = on
	case "keyboardDismissMode": scroll.dismisses = text
	case "refreshEnabled": scroll.refreshes = on
	case "refreshing": scroll.refreshing = on
	case let other: return unwritten("scroll option " + other)
	}
	m.redraw()
}

var told = Set<String>()
func unwritten(_ what: String) {
	if told.insert(what).inserted { FileHandle.standardError.write(Data("neon swiftui host: \(what) is not written yet\n".utf8)) }
}

let pictures = NSCache<NSString, Picture>()
var loading: Int32 = 0
@_cdecl("niImagesLoading") func niImagesLoading() -> Int32 { loading }

// Tells the program of each picture or failure in a later turn, as the UIKit host does.
func load(_ m: Model, _ source: String) {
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
	fetch(source, show)
}

func fetch(_ source: String, _ done: @escaping (Picture?, String) -> Void) {
	guard let url = URL(string: source) else { return DispatchQueue.main.async { done(nil, "malformed URI") } }
	loading += 1
	URLSession.shared.dataTask(with: url) { file, response, error in
		let picture = file.flatMap(Picture.init), status = (response as? HTTPURLResponse)?.statusCode ?? 200
		let failure = error?.localizedDescription ?? (200..<300 ~= status ? picture == nil ? "cannot decode image" : "" : "HTTP \(status)")
		DispatchQueue.main.async {
			loading -= 1
			if failure.isEmpty, let picture { pictures.setObject(picture, forKey: source as NSString) }
			done(failure.isEmpty ? picture : nil, failure)
		}
	}.resume()
}


private let empty = strdup("")!
@_cdecl("niSetProp") func niSetProp(_ view: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>?) {
	let m = model(view), text = value.map { String(cString: $0) } ?? ""
	if let field = m.field, setField(m, field, String(cString: name), text) { return }
	if let widget = m.widget, setWidget(m, widget, String(cString: name), text) { return }
	switch String(cString: name) {
	case "overflow": m.place(\.clips, text == "hidden")
	case "accessibilityLabel": m.place(\.label, text.isEmpty ? nil : text)
	case "numberOfLines": m.set(\.lines, Int(text).flatMap { $0 > 0 ? $0 : nil })
	case "accessibilityHint": m.set(\.hint, text.isEmpty ? nil : text)
	case "accessibilityRole", "role": m.set(\.role, text)
	case "accessibilityState": m.set(\.state, text.split(separator: ","))
	case "accessibilityValue": m.set(\.value, spokenValue(text))
	case "hitSlop":
		let side = text.split(separator: ",").compactMap { Double($0) }
		m.slop = side.count == 4 ? EdgeInsets(top: side[0], leading: side[1], bottom: side[2], trailing: side[3]) : EdgeInsets()
	case "accessibilityElementsHidden": m.set(\.hidden, text == "true")
	// A Button and a Text are elements already.
	case "accessible" where m.pressable || m.kind == .text: break
	case "ellipsizeMode": m.set(\.ellipsis, text == "head" ? .head : text == "middle" ? .middle : .tail)
	case "fontFamily":
		m.set(\.family, text)
		if !m.spans.isEmpty { setSpans(m, m.spans) }
	case "textSpans": setSpans(m, text)
	case "textAlign": m.set(\.align, text == "center" ? .center : text == "right" ? .trailing : .leading)
	case "source": load(m, text)
	case "resizeMode": m.set(\.resizes, text)
	case "blurRadius": m.set(\.blur, CGFloat(Double(text) ?? 0))
	case "animationType" where m.modal != nil: m.modal?.arrives = text
	#if !os(watchOS)
	case _ where m.foreign != nil: neonForeignProp(m.foreign!, name, value ?? UnsafePointer(empty))
	#endif
	case let other: unwritten("prop " + other)
	}
}

func setWidget(_ m: Model, _ widget: Widget, _ name: String, _ text: String) -> Bool {
	switch name {
	case "value": widget.on = text == "true"
	case "disabled": widget.enabled = text != "true"
	case "trackColorOn", "color": widget.tint = cssColor(text)
	case "trackColorOff": widget.offTint = cssColor(text)
	case "animating": widget.spins = text != "false"
	case "hidesWhenStopped": if text == "false" { return false }
	default: return false
	}
	m.redraw()
	return true
}

func setField(_ m: Model, _ field: Field, _ name: String, _ text: String) -> Bool {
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

// Records split by 0x1e, fields by 0x1f: text, colour, size, bold, italic, underline, line-through, press tag.
func setSpans(_ m: Model, _ spans: String) {
	m.spans = spans
	m.runs = spans.split(separator: "\u{1e}").compactMap { record in
		let f = record.split(separator: "\u{1f}", omittingEmptySubsequences: false)
		guard f.count == 8 else { return nil }
		return Run(text: String(f[0]), color: cssColor(String(f[1])), font: face(m.family, CGFloat(Double(f[2]) ?? 17), f[3] == "1", f[4] == "1"), underlined: f[5] == "1", struck: f[6] == "1", tag: Int32(f[7]) ?? 0)
	}
	m.text = m.runs.map(\.text).joined()
	m.redraw()
}

// "min,max,now,text"; the text is last and may hold commas.
func spokenValue(_ value: String) -> String {
	let f = value.split(separator: ",", maxSplits: 3, omittingEmptySubsequences: false)
	guard f.count == 4, f[3].isEmpty else { return f.count == 4 ? String(f[3]) : "" }
	guard let least = Int(f[0]), let most = Int(f[1]), let now = Int(f[2]), least < most, least...most ~= now else { return "" }
	return "\(now * 100 / (most - least)) percent"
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

@_cdecl("niSetFocused") func niSetFocused(_ view: UnsafeMutableRawPointer, _ focused: Int32) { focus(model(view), focused != 0) }
func focus(_ m: Model, _ focused: Bool) {
	guard let field = m.field else { return }
	if let act = field.focus { act(focused) } else { field.wanted = focused }
}

// The input being typed in. It stays in its plane when it scrolls away, or the keyboard would close under it.
weak var typing: Model?
