import SwiftUI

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

	private func lettered(_ view: some View) -> some View { view.font(Font(model.native)).multilineTextAlignment(model.align) }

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
