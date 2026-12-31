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
	#endif
	release(model(view))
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
	c.tellInput()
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
	if m.kind == .image || m.kind == .scroll || m.kind == .input || m.kind == .foreign { m.redraw() }
	#if os(iOS)
	if m.kind == .accessory { m.foreign?.bounds.size = frame.size }
	#endif
	if m.whole { relist(from: m) }
	relist(from: m.parent)
}
@_cdecl("niSetTransform") func niSetTransform(_ view: UnsafeMutableRawPointer, _ sx: Float, _ sy: Float, _ tx: Float, _ ty: Float) {
	let m = model(view)
	let scale = CGSize(width: CGFloat(sx), height: CGFloat(sy)), shift = CGSize(width: CGFloat(tx), height: CGFloat(ty))
	m.turn(\.scale, scale)
	m.turn(\.shift, shift)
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

var measured = CGSize.zero
@_cdecl("niMeasureText") func niMeasureText(_ view: UnsafeMutableRawPointer, _ maxWidth: Float) {
	let m = model(view)
	if m.kind == .toggle { return measured = MainActor.assumeIsolated { switchSize } }
	if m.kind == .input { return measured = inputSize(m, CGFloat(maxWidth)) }
	let size = fit(m.lettered, CGFloat(maxWidth), m.lines)
	measured = CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
	#if os(iOS)
	m.sinks = (measured.height - size.height) / 2
	#endif
}
extension Model {
	var lettered: NSAttributedString {
		let all = NSMutableAttributedString()
		for run in runs { all.append(NSAttributedString(string: run.text, attributes: [.font: run.font])) }
		if runs.isEmpty { all.append(NSAttributedString(string: text, attributes: [.font: native])) }
		let lines = NSMutableParagraphStyle()
		// How UIKit's label and SwiftUI's Text break a line, and a paragraph style does not by itself.
		lines.lineBreakStrategy = .standard
		(lines.alignment, lines.baseWritingDirection) = (alignment, direction)
		all.addAttribute(.paragraphStyle, value: lines, range: NSRange(location: 0, length: all.length))
		return all
	}
	private var alignment: NSTextAlignment {
		switch aligned {
		case "left": .left
		case "center": .center
		case "right": .right
		case "justify": .justified
		default: .natural
		}
	}
	var align: TextAlignment {
		switch aligned {
		case "left": .leading
		case "center": .center
		case "right": .trailing
		default: direction == .rightToLeft || direction == .natural && isMirrored ? .trailing : .leading
		}
	}
}
// The app speaks a language that is read from the right.
private let isMirrored = NSParagraphStyle.defaultWritingDirection(forLanguage: Bundle.main.preferredLocalizations.first ?? "en") == .rightToLeft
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
// SwiftUI draws a Text with the string drawing of UIKit and AppKit, so that is what measures it.
let inLines: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
func fit(_ text: NSAttributedString, _ width: CGFloat, _ lines: Int?) -> CGSize {
	func measured(_ text: NSAttributedString, _ height: CGFloat = .greatestFiniteMagnitude) -> CGSize { text.boundingRect(with: CGSize(width: width, height: height), options: inLines, context: nil).size }
	// The height of the lines that may show: all are as tall as each other in one font, whatever the script.
	func most(_ lines: Int) -> CGFloat {
		let whole = NSRange(location: 0, length: text.length)
		var same = NSRange()
		_ = text.attribute(.font, at: 0, longestEffectiveRange: &same, in: whole)
		if same == whole { return measured(NSAttributedString(string: "x", attributes: text.attributes(at: 0, effectiveRange: nil))).height * CGFloat(lines) }
		let set = CTFrameGetLines(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 1e6), transform: nil), nil)) as! [CTLine]
		if set.count <= lines { return .greatestFiniteMagnitude }
		return measured(text.attributedSubstring(from: NSRange(location: 0, length: CTLineGetStringRange(set[lines]).location))).height
	}
	#if !os(macOS)
	if text.length == 0 { return .zero }
	#endif
	var size = measured(text)
	if let lines, text.length > 0, case let most = most(lines) + 0.5, size.height > most {
		size = measured(text, most)
		size.width = lines == 1 ? cut(text, width) : width
	}
	return size
}
// How wide a line that is cut asks to be: a label of UIKit's takes all it may have, one of AppKit's what it then shows.
private func cut(_ text: NSAttributedString, _ width: CGFloat) -> CGFloat {
	let first = NSMutableAttributedString(attributedString: text), end = first.mutableString.range(of: "\n").location
	if end != NSNotFound { first.replaceCharacters(in: NSRange(location: end, length: text.length - end), with: "\u{2026}") }
	let whole = first.size().width
	if whole <= width { return whole }
	#if os(macOS)
	let letters = NSTextStorage(attributedString: first), set = NSLayoutManager(), box = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
	(box.lineFragmentPadding, box.maximumNumberOfLines, box.lineBreakMode) = (0, 1, .byTruncatingTail)
	set.addTextContainer(box)
	letters.addLayoutManager(set)
	return set.boundingRect(forGlyphRange: set.glyphRange(for: box), in: box).width
	#else
	return width
	#endif
}
@_cdecl("niMeasuredW") func niMeasuredW() -> Float { Float(measured.width) }
@_cdecl("niMeasuredH") func niMeasuredH() -> Float { Float(measured.height) }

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
	let prop = String(cString: name)
	if m.kind == .input, setField(m, prop, text) { return }
	if let widget = m.widget, setWidget(m, widget, prop, text) { return }
	switch prop {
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
