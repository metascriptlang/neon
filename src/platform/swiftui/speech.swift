import SwiftUI

// What a screen reader is told of a node, from its props as the program wrote them (src/components/primitives.ms
// accessibilityAttrs): what UIKit's host says on iOS and AppKit's on macOS.
let spokenProps: Set<String> = {
	var all: Set = ["accessible", "accessibilityLabel", "accessibilityHint", "accessibilityRole", "role", "accessibilityState", "accessibilityValue", "accessibilityElementsHidden", "accessibilityViewIsModal", "accessibilityActions"]
	#if os(macOS)
	all.insert("importantForAccessibility")
	#endif
	return all
}()

extension Model {
	func said(_ prop: String) -> String? { spoken[prop].flatMap { $0.isEmpty ? nil : $0 } }
	private func says(_ prop: String, _ value: String = "true") -> Bool { spoken[prop] == value }
	var states: [Substring] { said("accessibilityState")?.split(separator: ",") ?? [] }
	var hides: Bool { says("accessibilityElementsHidden") || says("importantForAccessibility", "no-hide-descendants") }
	var isModal: Bool { says("accessibilityViewIsModal") }
	// A line is "name" or "name\tlabel"; only one with a label is offered by name.
	var actions: [(name: String, label: String)] {
		(said("accessibilityActions")?.components(separatedBy: "\n") ?? []).map { line in
			let part = line.components(separatedBy: "\t")
			return (part[0], part.count > 1 ? part[1] : "")
		}
	}
	func has(_ action: String) -> Bool { tag != 0 && actions.contains { $0.name == action } }
	@discardableResult func act(_ action: String) -> Bool {
		if !has(action) { return false }
		tell(.action, action)
		return true
	}

	func speak(_ prop: String, _ text: String) {
		if spoken[prop] == text { return }
		spoken[prop] = text
		#if os(macOS)
		if !speaks { return }
		#endif
		redraw()
		relist(from: parent)
		relist(from: self)
	}
}

extension View {
	@ViewBuilder func when(_ on: Bool, _ change: (Self) -> some View) -> some View { if on { change(self) } else { self } }
}

struct Spoken: ViewModifier {
	let model: Model
	#if !os(macOS)
	@AccessibilityFocusState private var here: Bool
	#endif

	func body(content: Content) -> some View {
		let _ = model.drawn, states = model.states, value = model.spokenValue
		return gathered(content)
			.modifier(Named(model: model))
			.accessibilityHint(Text(verbatim: model.said("accessibilityHint") ?? ""), isEnabled: model.said("accessibilityHint") != nil)
			.accessibilityValue(Text(verbatim: value), isEnabled: !value.isEmpty)
			.accessibilityAddTraits(traits(states))
			.accessibilityHidden(model.isUnheard)
			.disabled(states.contains("disabled"))
			#if os(macOS)
			.accessibilityIdentifier(model.identity)
			#else
			.accessibilityFocused($here)
			.onAppear { model.hear = { here = true } }
			#endif
	}

	#if os(macOS)
	private func gathered(_ view: Content) -> Content { view }
	#else
	@ViewBuilder private func gathered(_ view: Content) -> some View {
		if model.gathers, !isButton {
			acting(view.accessibilityElement(children: model.isElement ? .ignore : .contain))
		} else if model.kind == .image, model.isElement {
			acting(view.accessibilityElement())
		} else {
			acting(view)
		}
	}

	@ViewBuilder private func acting(_ view: some View) -> some View {
		if model.actions.isEmpty, !isPressed, !isAdjustable { view } else {
			let named = model.actions.filter { !$0.label.isEmpty }
			view
				.accessibilityActions { ForEach(named, id: \.name) { action in Button { model.act(action.name) } label: { Text(verbatim: action.label) } } }
				// SwiftUI calls what has an action a button, which only a role does.
				.when(isPressed || model.has("activate")) { $0.accessibilityAction { if !model.act("activate") { model.press(model.tag) } }.accessibilityRemoveTraits(.isButton) }
				.when(isAdjustable) { $0.accessibilityAdjustableAction { model.act($0 == .increment ? "increment" : "decrement") } }
				.when(model.has("escape")) { $0.accessibilityAction(.escape) { model.act("escape") } }
				#if os(iOS)
				.when(model.has("magicTap")) { $0.accessibilityAction(.magicTap) { model.act("magicTap") } }
				#endif
		}
	}

	private var isAdjustable: Bool { model.has("increment") || model.has("decrement") || model.role == "adjustable" }
	private var isPressed: Bool { model.pressable && model.isElement && !isButton }
	// A press on a watch is a Button of SwiftUI's, which answers for itself.
	private var isButton: Bool {
		#if os(watchOS)
		return model.pressable
		#else
		return false
		#endif
	}
	#endif

	// src/platform/ios/bridge.m roleTraits.
	private func traits(_ states: [Substring]) -> AccessibilityTraits {
		var all: AccessibilityTraits = switch model.role {
		case "header", "heading": .isHeader
		case "button", "checkbox", "radio", "tab", "togglebutton", "combobox", "menuitem": .isButton
		case "imagebutton": [.isImage, .isButton]
		case "link": .isLink
		case "image", "img": .isImage
		case "key", "keyboardkey": .isKeyboardKey
		case "search": .isSearchField
		case "text", "summary": .isStaticText
		case "progressbar": .updatesFrequently
		default: model.kind == .image || model.kind == .svg ? .isImage : []
		}
		if states.contains("selected") { _ = all.insert(.isSelected) }
		if model.isModal { _ = all.insert(.isModal) }
		return all
	}
}

extension Model {
	var role: String { said("role") ?? said("accessibilityRole") ?? "" }
	var spokenLabel: String {
		if let own = said("accessibilityLabel") { return own }
		#if os(watchOS)
		if let field { return field.placeholder }
		if pressable { return "" }
		#endif
		#if os(macOS)
		return ""
		#else
		return kind == .view && isElement ? childrenLabel(", ") : ""
		#endif
	}
	// Reads the counters, so that a view which shows it follows its children.
	func childrenLabel(_ mark: String) -> String {
		_ = listed
		return children.map { child in
			_ = child.drawn
			return child.said("accessibilityLabel") ?? (child.kind == .text ? child.text : child.childrenLabel(mark))
		}.filter { !$0.isEmpty }.joined(separator: mark)
	}
	// A state that has a word, then the value's own text or how far it is.
	var spokenValue: String {
		let states = self.states, word = ["checked", "unchecked", "mixed", "expanded", "collapsed"].first { states.contains(Substring($0)) }
		return [word, said("accessibilityValue").map(valueText)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
	}
}

// "min,max,now,text"; the text is last and may hold commas.
func valueParts(_ value: String) -> [Substring]? {
	let part = value.split(separator: ",", maxSplits: 3, omittingEmptySubsequences: false)
	return part.count == 4 ? part : nil
}
func valueText(_ value: String) -> String {
	guard let part = valueParts(value) else { return "" }
	if !part[3].isEmpty { return String(part[3]) }
	guard let least = Int(part[0]), let most = Int(part[1]), let now = Int(part[2]), least < most, least...most ~= now else { return "" }
	return "\(now * 100 / (most - least)) percent"
}

@_cdecl("niAccessibilityFocus") func niAccessibilityFocus(_ view: UnsafeMutableRawPointer) {
	let m = model(view)
	DispatchQueue.main.async {
		#if os(macOS)
		m.hearOnMac()
		#else
		#if os(iOS)
		if let view = m.foreign { return UIAccessibility.post(notification: .layoutChanged, argument: view) }
		#endif
		m.hear?()
		#endif
	}
}

#if !os(macOS)
extension Model {
	private var isGroup: Bool { ["tablist", "radiogroup", "menu", "alert"].contains(role) }
	var isElement: Bool {
		switch kind {
		case .view: said("accessible").map { $0 == "true" } ?? (pressable || said("accessibilityLabel") != nil && !isGroup)
		case .image: said("accessible") == "true"
		case .svg: said("accessibilityLabel") != nil
		default: said("accessible") != "false"
		}
	}
	var isUnheard: Bool { hides || kind != .view && kind != .scroll && kind != .foreign && !isElement }
	// Its children are heard as one, apart from the others, or not at all, so they are drawn inside it.
	var gathers: Bool { kind == .view && (pressable || !spoken.isEmpty) && (isElement || isGroup || hides || isModal) }
	var speaks: Bool { pressable || !spoken.isEmpty }
}
#endif

// Its words, worked out only once something asks for them.
private struct Named: ViewModifier {
	let model: Model
	func body(content: Content) -> some View { content.accessibilityLabel { given in Words(model: model, given: given) } }
	private struct Words<Given: View>: View {
		let model: Model, given: Given
		var body: some View {
			let _ = model.drawn, label = model.spokenLabel
			if label.isEmpty { given } else { Text(verbatim: label) }
		}
	}
}
