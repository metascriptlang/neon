#if os(watchOS)
import SwiftUI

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
#endif
