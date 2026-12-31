#if os(macOS)
import SwiftUI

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

// SwiftUI has no word for most of AppKit's roles, nor for a range, a selected or an expanded state, so the root answers
// NSAccessibility itself, as the views of src/platform/macos/bridge.m do: an element stands for itself, a plain view for
// what it holds. A switch is SwiftUI's own element, found by its identifier, and a field is AppKit's.
extension Model {
	var identity: String { "neon-\(UInt(bitPattern: ObjectIdentifier(self).hashValue))" }
	var speaks: Bool { widget != nil }
	var gathers: Bool { false }
	var isUnheard: Bool { hides }
	var isElement: Bool {
		if hides || said("importantForAccessibility") == "no" { return false }
		if kind == .scroll { return true }
		return said("accessible").map { $0 == "true" } ?? (kind == .text || said("importantForAccessibility") == "yes")
	}
	var element: Speaker {
		if let speaker { return speaker }
		let made = Speaker(self)
		speaker = made
		return made
	}
	func heard(_ root: RootView) -> [Any] {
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
	var root: RootView? { roots.first { $0.model === top } }
	func hearOnMac() { if kind == .input { focus(self, true) } else { root?.focusSpoken(self) } }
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
	func native(_ m: Model) -> Any? {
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
