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
	fileprivate var states: [Substring] { said("accessibilityState")?.split(separator: ",") ?? [] }
	fileprivate var hides: Bool { says("accessibilityElementsHidden") || says("importantForAccessibility", "no-hide-descendants") }
	fileprivate var isModal: Bool { says("accessibilityViewIsModal") }
	// A line is "name" or "name\tlabel"; only one with a label is offered by name.
	fileprivate var actions: [(name: String, label: String)] {
		(said("accessibilityActions")?.components(separatedBy: "\n") ?? []).map { line in
			let part = line.components(separatedBy: "\t")
			return (part[0], part.count > 1 ? part[1] : "")
		}
	}
	fileprivate func has(_ action: String) -> Bool { tag != 0 && actions.contains { $0.name == action } }
	@discardableResult fileprivate func act(_ action: String) -> Bool {
		if !has(action) { return false }
		tell(15, action)
		return true
	}
	fileprivate func press() { for phase: Int32 in [0, 1, 2] { touch(phase, tag) } }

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
	@ViewBuilder fileprivate func when(_ on: Bool, _ change: (Self) -> some View) -> some View { if on { change(self) } else { self } }
}

struct Spoken: ViewModifier {
	let model: Model
	#if !os(macOS)
	@AccessibilityFocusState private var here: Bool
	#endif

	func body(content: Content) -> some View {
		let states = model.states, label = model.spokenLabel, value = model.spokenValue
		return gathered(content)
			.accessibilityLabel(Text(verbatim: label), isEnabled: !label.isEmpty)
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
		if model.actions.isEmpty, !isPressed { view } else {
			let named = model.actions.filter { !$0.label.isEmpty }
			view
				.accessibilityActions { ForEach(named, id: \.name) { action in Button { model.act(action.name) } label: { Text(verbatim: action.label) } } }
				// SwiftUI calls what has an action a button, which only a role does.
				.when(isPressed || model.has("activate")) { $0.accessibilityAction { if !model.act("activate") { model.press() } }.accessibilityRemoveTraits(.isButton) }
				.when(model.has("increment") || model.has("decrement")) { $0.accessibilityAdjustableAction { model.act($0 == .increment ? "increment" : "decrement") } }
				.when(model.has("escape")) { $0.accessibilityAction(.escape) { model.act("escape") } }
				#if os(iOS)
				.when(model.has("magicTap")) { $0.accessibilityAction(.magicTap) { model.act("magicTap") } }
				#endif
		}
	}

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
	fileprivate var role: String { said("role") ?? said("accessibilityRole") ?? "" }
	fileprivate var spokenLabel: String {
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
	fileprivate func childrenLabel(_ mark: String) -> String {
		_ = listed
		return children.map { child in
			_ = child.drawn
			return child.said("accessibilityLabel") ?? (child.kind == .text ? child.text : child.childrenLabel(mark))
		}.filter { !$0.isEmpty }.joined(separator: mark)
	}
	// A state that has a word, then the value's own text or how far it is.
	fileprivate var spokenValue: String {
		let states = self.states, word = ["checked", "unchecked", "mixed", "expanded", "collapsed"].first { states.contains(Substring($0)) }
		return [word, said("accessibilityValue").map(valueText)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
	}
}

// "min,max,now,text"; the text is last and may hold commas.
private func valueParts(_ value: String) -> [Substring]? {
	let part = value.split(separator: ",", maxSplits: 3, omittingEmptySubsequences: false)
	return part.count == 4 ? part : nil
}
private func valueText(_ value: String) -> String {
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

#if os(macOS)
// The settings of the system that AccessibilityInfo asks for, and their changes; src/platform/ios/accessibility.m tells an iPhone's.
func spokenAnswer(_ name: String, _ arg: String) -> String {
	if name == "a11y.announceQueue" {
		AccessibilityNotification.Announcement(arg.components(separatedBy: fieldMark)[1]).post()
		return ""
	}
	_ = settingsHeard
	return settings[String(name.dropFirst(5))]?() == true ? "1" : "0"
}
private let settings: [String: () -> Bool] = [
	"screenReader": { NSWorkspace.shared.isVoiceOverEnabled }, "reduceMotion": { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
	"invertColors": { NSWorkspace.shared.accessibilityDisplayShouldInvertColors }, "reduceTransparency": { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency },
	"darkerSystemColors": { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast },
]
private let settingsHeard: Void = {
	NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
		neonAppEvent(7, settings["reduceMotion"]!() ? "1" : "0")
		for name in ["invertColors", "reduceTransparency", "darkerSystemColors"] { neonAppEvent(15, name + "Changed" + fieldMark + (settings[name]!() ? "1" : "0")) }
	}
	_ = reader
}()
private var isRead = false
private let reader = NSWorkspace.shared.observe(\.isVoiceOverEnabled, options: .initial) { _, _ in
	DispatchQueue.main.async {
		if isRead == NSWorkspace.shared.isVoiceOverEnabled { return }
		isRead.toggle()
		neonAppEvent(3, isRead ? "1" : "0")
	}
}
#endif

#if !os(macOS)
extension Model {
	private var isGroup: Bool { ["tablist", "radiogroup", "menu", "alert"].contains(role) }
	fileprivate var isElement: Bool {
		switch kind {
		case .view: said("accessible").map { $0 == "true" } ?? (pressable || said("accessibilityLabel") != nil && !isGroup)
		case .image: said("accessible") == "true"
		case .svg: said("accessibilityLabel") != nil
		default: said("accessible") != "false"
		}
	}
	fileprivate var isUnheard: Bool { hides || kind != .view && kind != .scroll && kind != .foreign && !isElement }
	// Its children are heard as one, apart from the others, or not at all, so they are drawn inside it.
	var gathers: Bool { kind == .view && (pressable || !spoken.isEmpty) && (isElement || isGroup || hides || isModal) }
	var speaks: Bool { pressable || !spoken.isEmpty }
}
#endif

#if os(macOS)
// SwiftUI has no word for most of AppKit's roles, nor for a range, a selected or an expanded state, so the root answers
// NSAccessibility itself, as the views of src/platform/macos/bridge.m do: an element stands for itself, a plain view for
// what it holds. A switch is SwiftUI's own element, found by its identifier, and a field is AppKit's.
extension Model {
	fileprivate var identity: String { "neon-\(UInt(bitPattern: ObjectIdentifier(self).hashValue))" }
	var speaks: Bool { widget != nil }
	var gathers: Bool { false }
	fileprivate var isUnheard: Bool { hides }
	fileprivate var isElement: Bool {
		if hides || said("importantForAccessibility") == "no" { return false }
		if kind == .scroll { return true }
		return said("accessible").map { $0 == "true" } ?? (kind == .text || said("importantForAccessibility") == "yes")
	}
	fileprivate var element: Speaker {
		if let speaker { return speaker }
		let made = Speaker(self)
		speaker = made
		return made
	}
	fileprivate func heard(_ root: RootView) -> [Any] {
		if hides { return [] }
		if let foreign { return NSAccessibility.unignoredChildren(from: [foreign]) }
		// Nothing under a Modal is heard while it stands.
		return (children.last { $0.modal != nil }.map { [$0] } ?? children).flatMap { child -> [Any] in
			if child.hides { return [] }
			if let input = child.foreign as? NeonInput, let field = input.editingView() {
				field.setAccessibilityLabel(child.said("accessibilityLabel"))
				field.setAccessibilityHelp(child.said("accessibilityHint"))
				return NSAccessibility.unignoredChildren(from: [field])
			}
			if child.kind == .toggle { return root.native(child).map { [$0] } ?? [] }
			return child.isElement ? [child.element] : child.heard(root)
		}
	}
	private var top: Model { var m = self; while let parent = m.parent { m = parent }; return m }
	fileprivate var root: RootView? { roots.first { $0.model === top } }
	fileprivate func hearOnMac() { if kind == .input { focus(self, true) } else { root?.focusSpoken(self) } }
}

final class Speaker: NSAccessibilityElement {
	private weak var model: Model?
	init(_ model: Model) {
		self.model = model
		super.init()
	}

	override func isAccessibilityElement() -> Bool { model != nil }
	override func accessibilityParent() -> Any? {
		var at = model?.parent
		while let m = at { if m.isElement { return m.element }; at = m.parent }
		return model?.root
	}
	override func accessibilityChildren() -> [Any]? { model.flatMap { m in m.root.map { m.heard($0) } } }
	override func accessibilityWindow() -> Any? { model?.root?.window }
	override func accessibilityTopLevelUIElement() -> Any? { model?.root?.window }
	override func accessibilityFrame() -> NSRect {
		guard let model, let root = model.root, let window = root.window, let place = placeInWindow(model) else { return .zero }
		return window.convertToScreen(root.convert(place, to: nil))
	}
	override func isAccessibilityFocused() -> Bool { model?.root?.spoken === self }

	override func accessibilityRole() -> NSAccessibility.Role? {
		guard let model else { return .unknown }
		if model.kind == .scroll { return .scrollArea }
		return neonSpokenRole(model.said("role"), model.said("accessibilityRole")) ?? (model.kind == .text ? .staticText : .unknown)
	}
	// A Text keeps its words in the value.
	override func accessibilityLabel() -> String? {
		guard let model, model.kind != .text else { return nil }
		if let own = model.said("accessibilityLabel") { return own }
		let label = model.kind == .scroll ? "" : model.childrenLabel(" ")
		return label.isEmpty ? nil : label
	}
	override func accessibilityHelp() -> String? { model?.said("accessibilityHint") }
	override func accessibilityValue() -> Any? {
		guard let model else { return nil }
		if let part = valueParts(model.said("accessibilityValue") ?? "") {
			if !part[3].isEmpty { return String(part[3]) }
			if let now = number(2) { return now }
		}
		let states = model.states
		switch accessibilityRole() {
		case NSAccessibility.Role.checkBox?, NSAccessibility.Role.radioButton?, NSAccessibility.Role.disclosureTriangle?:
			return states.contains("mixed") ? 2 : states.contains("checked") || states.contains("selected") ? 1 : states.contains("unchecked") ? 0 : nil
		case NSAccessibility.Role.staticText?: return model.kind == .text ? model.said("accessibilityLabel") ?? model.text : accessibilityLabel()
		default: return nil
		}
	}
	private func number(_ at: Int) -> NSNumber? { valueParts(model?.said("accessibilityValue") ?? "").flatMap { Double($0[at]) }.map(NSNumber.init) }
	override func accessibilityMinValue() -> Any? { number(0) }
	override func accessibilityMaxValue() -> Any? { number(1) }
	override func isAccessibilityEnabled() -> Bool { !(model?.states.contains("disabled") ?? false) }
	override func isAccessibilitySelected() -> Bool { model?.states.contains("selected") ?? false }
	override func isAccessibilityExpanded() -> Bool { model?.states.contains("expanded") ?? false }
	override func isAccessibilityModal() -> Bool { model?.isModal ?? false }

	override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
		let named = model?.actions.filter { !$0.label.isEmpty } ?? []
		return named.isEmpty ? nil : named.map { action in NSAccessibilityCustomAction(name: action.label) { [weak self] in self?.model?.act(action.name) ?? false } }
	}
	override func accessibilityPerformPress() -> Bool {
		guard let model, isAccessibilityEnabled() else { return false }
		if model.act("activate") { return true }
		if !model.pressable || model.tag == 0 { return false }
		model.press()
		return true
	}
	override func accessibilityPerformCancel() -> Bool { model?.act("escape") ?? false }
	override func accessibilityPerformIncrement() -> Bool { model?.act("increment") ?? false }
	override func accessibilityPerformDecrement() -> Bool { model?.act("decrement") ?? false }
	override func accessibilityPerformShowMenu() -> Bool { model?.act("showMenu") ?? false }
	// An action is offered only when the node can do it.
	override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
		guard let model else { return false }
		switch selector {
		case #selector(accessibilityPerformPress): return model.has("activate") || model.pressable
		case #selector(accessibilityPerformIncrement): return model.has("increment")
		case #selector(accessibilityPerformDecrement): return model.has("decrement")
		case #selector(accessibilityPerformShowMenu): return model.has("showMenu")
		case #selector(accessibilityPerformCancel): return model.has("escape")
		default: return true
		}
	}
}

// AppKit tells VoiceOver of a view that comes or goes by itself, and of these elements only when it is told.
func heardAnew() {
	_ = reader
	if isRead { for root in roots { NSAccessibility.post(element: root, notification: .layoutChanged) } }
}

extension RootView {
	func spokenChildren() -> [Any] { model.heard(self) }
	func spokenAt(_ screen: NSPoint) -> Any? {
		guard let window, let found = hit(model, convert(window.convertPoint(fromScreen: screen), from: nil)) else { return nil }
		var at: Model? = found.model
		while let m = at {
			if m.kind == .input || m.kind == .toggle { return native(m) }
			if m.isElement { return m.element }
			if let view = m.foreign { return view.accessibilityHitTest(screen) ?? view }
			at = m.parent
		}
		return self
	}
	func focusSpoken(_ m: Model) {
		spoken = m.element
		NSAccessibility.post(element: m.element, notification: .focusedUIElementChanged)
	}
	fileprivate func native(_ m: Model) -> Any? {
		func find(_ from: [Any]?) -> Any? {
			for case let node as NSAccessibilityProtocol in from ?? [] {
				if node.accessibilityIdentifier() == m.identity { return node }
				if let found = find(node.accessibilityChildren()) { return found }
			}
			return nil
		}
		return find(drawnChildren())
	}
}
#endif
