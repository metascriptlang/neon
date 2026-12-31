import SwiftUI

// The inputs being typed in, one a window. Each stays in its plane when it scrolls away, or the keyboard would close under it.
var typing: [Model] = []
func hold(_ m: Model) {
	if typing.contains(where: { $0 === m }) { return }
	typing.append(m)
	var at = m.parent
	while let above = at { relist(from: above); at = above.parent }
}
func release(_ m: Model) {
	guard let at = typing.firstIndex(where: { $0 === m }) else { return }
	typing.remove(at: at)
	relist(from: m.parent)
}

@_cdecl("niSetFocused") func niSetFocused(_ view: UnsafeMutableRawPointer, _ focused: Int32) { focus(model(view), focused != 0) }

#if os(watchOS)
// What only a TextInput has on a watch.
final class Field {
	let multiline: Bool
	var placeholder = ""
	var placeholderColor = Color.gray
	var editable = true
	var secure = false
	var returnKey = ""
	var corrects: Bool?
	var capitalize = ""
	var blursOnSubmit: Bool
	var maxLength: Int?
	var insets = EdgeInsets()
	// A text the limit refused, shown for one update: SwiftUI writes a field again only when its value differs from the last.
	var refused: String?
	// The focus asked for before SwiftUI has made the view.
	var wanted = false
	var focus: ((Bool) -> Void)?
	init(multiline: Bool) { (self.multiline, blursOnSubmit) = (multiline, !multiline) }
}

func madeInput(_ multiline: Bool) -> UnsafeMutableRawPointer {
	let m = Model(.input)
	m.field = Field(multiline: multiline)
	return Unmanaged.passRetained(m).toOpaque()
}
func letter(_ m: Model) {}
func inputSize(_ m: Model, _ width: CGFloat) -> CGSize {
	let field = m.field!
	let sides = field.insets.leading + field.insets.trailing, ends = field.insets.top + field.insets.bottom
	// Core Text gives no line to an empty text or after a last line break, where the caret stands.
	let text = !field.multiline ? " " : m.text.isEmpty || m.text.hasSuffix("\n") ? m.text + " " : m.text
	return CGSize(width: width, height: fit(NSAttributedString(string: text, attributes: [.font: m.native]), max(0, width - sides), nil).height.rounded(.up) + ends)
}
func focus(_ m: Model, _ focused: Bool) {
	guard let field = m.field else { return }
	if let act = field.focus { act(focused) } else { field.wanted = focused }
}

func setField(_ m: Model, _ name: String, _ text: String) -> Bool {
	guard let field = m.field else { return false }
	switch name {
	case "value": if m.text != text { m.text = text }
	case "defaultValue": if m.text.isEmpty { m.text = text }
	case "placeholder": field.placeholder = text
	case "placeholderTextColor": field.placeholderColor = cssColor(text) ?? .gray
	case "editable": field.editable = text != "false"
	case "secureTextEntry": field.secure = text == "true"
	case "returnKeyType": field.returnKey = text
	case "autoCorrect": field.corrects = text.isEmpty ? nil : text == "true"
	case "autoCapitalize": field.capitalize = text
	case "blurOnSubmit": field.blursOnSubmit = text.isEmpty ? !field.multiline : text == "true"
	case "maxLength": field.maxLength = Int(text)
	case "autoFocus": if text == "true" { focus(m, true) }
	case "multiline", "keyboardType": break
	case "textInsets":
		let side = text.split(separator: ",").compactMap { Double($0) }
		guard side.count == 4 else { return false }
		field.insets = EdgeInsets(top: side[1], leading: side[0], bottom: side[3], trailing: side[2])
	default: return false
	}
	m.redraw()
	return true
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
				if now == (typing.first === model) { return }
				if let left = typing.first {
					release(left)
					left.tell(2, left.text)
				}
				guard now else { return }
				hold(model)
				model.tell(1, model.text)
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

	// A watch types on a screen of its own and draws a field as a button wider than its text, in every style. That button
	// lies unseen over the text, where it takes the tap.
	private var placed: some View {
		inFrame(written.accessibilityHidden(true))
			.overlay { entry.accessibilityLabel(Text(verbatim: field.placeholder)).textInputAutocapitalization(capitals).textFieldStyle(.plain).foregroundStyle(.clear).opacity(0.02).frame(width: model.frame.width, height: model.frame.height).clipped().contentShape(Rectangle()) }
	}

	private var written: some View {
		let empty = model.text.isEmpty
		let text = empty ? field.placeholder : field.secure ? String(repeating: "\u{2022}", count: model.text.count) : model.text
		return lettered(Text(verbatim: text).foregroundStyle(empty ? field.placeholderColor : model.color)).lineLimit(field.multiline ? nil : 1)
	}

	private func lettered(_ view: some View) -> some View { view.font(Font(model.native)).multilineTextAlignment(model.align) }

	private func inFrame(_ view: some View) -> some View {
		view.frame(maxWidth: .infinity, alignment: Alignment(horizontal: model.align.edge, vertical: .center))
			.padding(field.insets)
			.frame(width: model.frame.width, height: model.frame.height, alignment: field.multiline ? .top : .center)
	}

	@ViewBuilder private var entry: some View {
		let text = Binding(get: { field.refused ?? model.text }, set: typed)
		let prompt = Text(verbatim: "")
		if field.secure {
			SecureField(text: text, prompt: prompt) { EmptyView() }
		} else {
			TextField(text: text, prompt: prompt, axis: field.multiline ? .vertical : .horizontal) { EmptyView() }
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

	private var capitals: TextInputAutocapitalization {
		switch field.capitalize {
		case "none": .never
		case "words": .words
		case "characters": .characters
		default: .sentences
		}
	}
}

@_cdecl("niInputAccessoryViewCreate") func niInputAccessoryViewCreate() -> UnsafeMutableRawPointer { made(.accessory) }
@_cdecl("neonAccessory") func neonAccessory(_ view: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer { view }
#else
// The class of the older host (src/platform/ios/input.m, src/platform/macos/input.m), because SwiftUI's TextField says nothing
// of a text an input method is still composing, of a key or of what stands above the keyboard.
private let inputs = NSMapTable<PlatformView, Model>.weakToWeakObjects()

func madeInput(_ multiline: Bool) -> UnsafeMutableRawPointer {
	let m = Model(.input)
	#if os(macOS)
	let view: PlatformView = NeonInput(multiline: multiline)
	#else
	let view: PlatformView = multiline ? NeonTextArea(frame: .zero) : NeonInput(frame: .zero)
	#endif
	m.foreign = view
	inputs.setObject(m, forKey: view)
	return Unmanaged.passRetained(m).toOpaque()
}

private var leaving: Set<Model> = []
@_cdecl("neonInputEvent") func neonInputEvent(_ view: PlatformView, _ phase: Int32, _ value: NSString) {
	guard let m = inputs.object(forKey: view) else { return }
	if phase == 1 {
		focusOnArrival(view, false)
		leaving.remove(m)
		hold(m)
	} else if phase == 2 {
		// AppKit has yet to take the text out of its editor, and loses it when the field leaves the window before that.
		leaving.insert(m)
		DispatchQueue.main.async {
			guard leaving.remove(m) != nil else { return }
			release(m)
			neonSettle()
		}
	}
	m.tell(phase, value as String)
}

private func focusOnArrival(_ view: PlatformView, _ wanted: Bool) {
	#if os(macOS)
	(view as! NeonInput).autoFocus = wanted
	#else
	(view as? NeonInput)?.neonAutoFocus = wanted
	(view as? NeonTextArea)?.neonAutoFocus = wanted
	#endif
}

func focus(_ m: Model, _ focused: Bool) {
	guard m.kind == .input, let view = m.foreign else { return }
	if view.window == nil {
		focusOnArrival(view, focused)
		return focused ? hold(m) : release(m)
	}
	#if os(macOS)
	(view as! NeonInput).focus(focused)
	#else
	_ = focused ? view.becomeFirstResponder() : view.resignFirstResponder()
	#endif
}

func letter(_ m: Model) {
	#if os(macOS)
	let view = m.foreign as! NeonInput
	(view.color, view.fontSize, view.bold) = (NSColor(m.color), m.size, m.bold)
	view.applyStyle()
	#else
	let color = UIColor(m.color), font = m.native as UIFont
	if let field = m.foreign as? NeonInput { (field.textColor, field.font) = (color, font) }
	if let area = m.foreign as? NeonTextArea { (area.textColor, area.font, area.neonPlaceholder.font) = (color, font, font) }
	#endif
}

func inputSize(_ m: Model, _ width: CGFloat) -> CGSize {
	#if os(macOS)
	return (m.foreign as! NeonInput).measure(width)
	#else
	let size = m.foreign!.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
	return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
	#endif
}

func setField(_ m: Model, _ name: String, _ text: String) -> Bool {
	switch name {
	case "autoFocus": if text == "true" { focus(m, true) }
	case "value", "defaultValue", "placeholder", "placeholderTextColor", "editable", "secureTextEntry", "keyboardType", "returnKeyType", "autoCorrect",
		"autoCapitalize", "blurOnSubmit", "maxLength", "multiline", "textInsets", "selection", "inputAccessoryViewID":
		write(m, name, text)
	case "fontFamily", "textAlign", "writingDirection":
		#if os(macOS)
		write(m, name, text)
		#else
		if name == "fontFamily" {
			m.family = text
			letter(m)
		} else if name == "writingDirection" {
			neonInputDirection(m.foreign, neonWritingDirection(text))
		} else {
			(m.foreign as? NeonInput)?.textAlignment = neonTextAlignment(text)
			(m.foreign as? NeonTextArea)?.textAlignment = neonTextAlignment(text)
		}
		#endif
	default: return false
	}
	return true
}

private func write(_ m: Model, _ name: String, _ text: String) {
	#if os(macOS)
	(m.foreign as! NeonInput).setProp(name, value: text)
	#else
	neonInputProp(m.foreign, name, text)
	#endif
}
#endif

#if os(macOS)
@_cdecl("neonFont") func neonFont(_ family: NSString?, _ size: CGFloat, _ bold: ObjCBool, _ italic: ObjCBool) -> NSFont { face((family ?? "") as String, size, bold.boolValue, italic.boolValue) }
#elseif os(iOS)
// An InputAccessoryView (src/platform/ios/inputAccessoryView.m): UIKit puts it above the keyboard, in a window of its own, and
// SwiftUI draws its children there.
@_cdecl("neonAccessory") func neonAccessory(_ view: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
	let m = Model(.accessory), bar = Unmanaged<UIView>.fromOpaque(view).takeRetainedValue()
	let inside = UIHostingController(rootView: Plane(model: m))
	inside.safeAreaRegions = []
	inside.view.backgroundColor = .clear
	inside.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
	inside.view.addGestureRecognizer(Touches(m))
	bar.addSubview(inside.view)
	(m.foreign, m.inside) = (bar, inside)
	return Unmanaged.passRetained(m).toOpaque()
}
#endif
