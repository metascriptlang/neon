import SwiftUI

#if os(iOS)
// src/platform/ios/app.m and the modules behind it answer for the app, as on the UIKit host. They ask this file for a picture.
@_cdecl("niImageFetch") func niImageFetch(_ source: NSString, _ done: @escaping @convention(block) (UIImage?, NSString?) -> Void) {
	func tell(_ picture: Picture?, _ failure: String) {
		done(picture.map { UIImage(cgImage: $0.pixels, scale: 1, orientation: $0.size.width == CGFloat($0.pixels.width) ? .up : .right) }, failure.isEmpty ? nil : failure as NSString)
	}
	if let kept = pictures.object(forKey: source) { DispatchQueue.main.async { tell(kept, "") } } else { fetch(source as String, tell) }
}
#else
// What the window last said of itself.
@Observable final class AppDesk {
	var dialogs: [Dialog] = []
	@ObservationIgnored var phase = "active"
	@ObservationIgnored var shown = false
	// The URL that started the app: one that comes before the app was ever active.
	@ObservationIgnored var launchedBy = ""
	@ObservationIgnored var pixels = 1.0
	@ObservationIgnored var letters = 1.0
	@ObservationIgnored var screen = CGSize.zero
	@ObservationIgnored var senses: [String: Bool] = [:]
}
let desk = AppDesk()
let fieldMark = "\u{1f}", recordMark = "\u{1e}"

struct Dialog: Identifiable {
	struct Choice: Identifiable { let id: Int, name: String, role: ButtonRole?, barred: Bool }
	let id: String, title: String, message: String, choices: [Choice]
	// A sheet of actions, not an alert.
	let sheet: Bool
}

@_cdecl("neonAppCall") func neonAppCall(_ name: UnsafePointer<CChar>, _ arg: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? { strdup(answer(String(cString: name), String(cString: arg))) }
func answer(_ name: String, _ arg: String) -> String {
	switch name {
	case "platform":
		let version = ProcessInfo.processInfo.operatingSystemVersion
		return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
	case "isPad": return "0"
	case "pixelRatio": return "\(desk.pixels)"
	case "fontScale": return "\(desk.letters)"
	case "screen": return "\(desk.screen.width)\(fieldMark)\(desk.screen.height)"
	case "appState": return desk.phase
	case "image.size":
		let asked = arg.components(separatedBy: fieldMark)
		func tell(_ picture: Picture?, _ failure: String) {
			neonAppEvent(8, [asked[0], "\(picture?.size.width ?? 0)", "\(picture?.size.height ?? 0)", failure].joined(separator: fieldMark))
		}
		if let kept = pictures.object(forKey: asked[1] as NSString) { DispatchQueue.main.async { tell(kept, "") } } else { fetch(asked[1], tell) }
		return ""
	default:
		#if os(watchOS)
		return answerOnWatch(name, arg)
		#else
		fatalError("neon swiftui host: Ion answers \"\(name)\" on a Mac")
		#endif
	}
}
#endif

#if os(watchOS)
private func answerOnWatch(_ name: String, _ arg: String) -> String {
	switch name {
	case "keyboard.dismiss": for now in typing { focus(now, false) }
	case "exitApp": break
	case "linking.initial": return desk.launchedBy
	case "linking.canOpen": return opens(arg) ? "1" : "0"
	case "linking.open":
		guard opens(arg), let url = URL(string: arg) else { return "0" }
		WKApplication.shared().openSystemURL(url)
		return "1"
	case "linking.settings": return "0"
	case "a11y.announce": AccessibilityNotification.Announcement(arg).post()
	case "a11y.announceQueue":
		let asked = arg.components(separatedBy: fieldMark)
		var said = AttributedString(asked[1])
		said.accessibilitySpeechAnnouncementPriority = asked[0] == "1" ? .low : .high
		AccessibilityNotification.Announcement(said).post()
	case _ where name.hasPrefix("a11y."):
		guard let on = desk.senses[String(name.dropFirst(5))] else { fatalError("neon swiftui host: a watch does not tell \"\(name)\"") }
		return on ? "1" : "0"
	case "alert":
		let records = arg.components(separatedBy: recordMark), head = records[0].components(separatedBy: fieldMark)
		desk.dialogs.append(Dialog(id: head[0], title: head[1], message: head[2], choices: records.dropFirst().enumerated().map { at, record in
			let button = record.components(separatedBy: fieldMark)
			return .init(id: at, name: button[0], role: button[1] == "cancel" ? .cancel : button[1] == "destructive" ? .destructive : nil, barred: false)
		}, sheet: false))
	case "actionsheet.show":
		let records = arg.components(separatedBy: recordMark), head = records[0].components(separatedBy: fieldMark)
		let destructive = head[4].split(separator: ","), barred = head[5].split(separator: ",")
		desk.dialogs.append(Dialog(id: head[0], title: head[1], message: head[2], choices: records.dropFirst().enumerated().map { at, name in
			.init(id: at, name: name, role: destructive.contains("\(at)") ? .destructive : head[3] == "\(at)" ? .cancel : nil, barred: barred.contains("\(at)"))
		}, sheet: true))
	case "actionsheet.dismiss":
		guard let last = desk.dialogs.lastIndex(where: \.sheet) else { return "" }
		return desk.dialogs.remove(at: last).id
	case "share": fatalError("neon swiftui host: Share.share: a watch has no share sheet")
	default: return niModuleCall(name, arg)
	}
	return ""
}

// A watch opens calls and messages alone.
private func opens(_ link: String) -> Bool { ["tel", "sms"].contains(URL(string: link)?.scheme) }

struct Dialogs: ViewModifier {
	func body(content: Content) -> some View {
		let shown = desk.dialogs.first
		content
			.alert(Text(verbatim: shown?.title ?? ""), isPresented: .constant(shown?.sheet == false), presenting: shown, actions: choices, message: message)
			.confirmationDialog(Text(verbatim: shown?.title ?? ""), isPresented: .constant(shown?.sheet == true), titleVisibility: shown?.title.isEmpty == false ? .visible : .hidden, presenting: shown, actions: choices, message: message)
	}
	private func choices(_ dialog: Dialog) -> some View {
		ForEach(dialog.choices) { choice in
			Button(role: choice.role) {
				desk.dialogs.removeAll { $0.id == dialog.id }
				neonAppEvent(dialog.sheet ? 16 : 2, dialog.id + fieldMark + String(choice.id))
			} label: { Text(verbatim: choice.name) }.disabled(choice.barred)
		}
	}
	@ViewBuilder private func message(_ dialog: Dialog) -> some View { if !dialog.message.isEmpty { Text(verbatim: dialog.message) } }
}

// What the accessibility settings say, for AccessibilityInfo.
struct Senses: ViewModifier {
	@Environment(\.accessibilityVoiceOverEnabled) private var speaks
	@Environment(\.accessibilityReduceMotion) private var still
	@Environment(\.accessibilityInvertColors) private var inverted
	@Environment(\.accessibilityReduceTransparency) private var opaque
	@Environment(\.colorSchemeContrast) private var contrast
	@Environment(\.legibilityWeight) private var weight

	func body(content: Content) -> some View {
		let now = ["screenReader": speaks, "reduceMotion": still, "invertColors": inverted, "reduceTransparency": opaque, "darkerSystemColors": contrast == .increased, "boldText": weight == .bold]
		let _ = desk.senses = now
		content.onChange(of: now) { before, now in
			for (name, on) in now where before[name] != on {
				let kind: Int32 = name == "screenReader" ? 3 : name == "reduceMotion" ? 7 : 15
				neonAppEvent(kind, (kind == 15 ? name + "Changed" + fieldMark : "") + (on ? "1" : "0"))
			}
		}
	}
}

extension DynamicTypeSize {
	// The scale of each size on the UIKit host (src/platform/ios/app.m fontScale).
	var scale: Double {
		switch self {
		case .xSmall: 0.823
		case .small: 0.882
		case .medium: 0.941
		case .xLarge: 1.118
		case .xxLarge: 1.235
		case .xxxLarge: 1.353
		case .accessibility1: 1.786
		case .accessibility2: 2.143
		case .accessibility3: 2.643
		case .accessibility4: 3.143
		case .accessibility5: 3.571
		default: 1
		}
	}
}
#endif

// Moves VoiceOver to a node. SwiftUI makes the elements, so the one that lies where the node does is looked for.
@_cdecl("niAccessibilityFocus") func niAccessibilityFocus(_ view: UnsafeMutableRawPointer) {
	#if os(watchOS)
	unwritten("accessibility focus")
	#else
	let m = model(view)
	DispatchQueue.main.async {
		guard let place = placeInWindow(m), let host = hostView(m) else { return }
		func find(_ at: NSObject, _ want: CGRect) -> NSObject? {
			let (frame, inside) = spoken(at)
			if inside.isEmpty { return frame.map { abs($0.minX - want.minX) + abs($0.minY - want.minY) + abs($0.maxX - want.maxX) + abs($0.maxY - want.maxY) < 4 } == true ? at : nil }
			return inside.lazy.compactMap { find($0, want) }.first
		}
		#if os(iOS)
		if let found = find(host, host.convert(place, to: nil)) { UIAccessibility.post(notification: .layoutChanged, argument: found) }
		#else
		guard let window = host.window, let found = find(host, window.convertToScreen(host.convert(place, to: nil))) else { return }
		NSAccessibility.post(element: found, notification: .focusedUIElementChanged)
		#endif
	}
	#endif
}
#if os(iOS)
private func hostView(_ m: Model) -> UIView? { NeonController.shown?.view }
private func spoken(_ at: NSObject) -> (CGRect?, [NSObject]) {
	(at.isAccessibilityElement ? at.accessibilityFrame : nil, at.isAccessibilityElement ? [] : at.accessibilityElements as? [NSObject] ?? (at as? UIView)?.subviews ?? [])
}
#elseif os(macOS)
private func hostView(_ m: Model) -> NSView? { rootView(of: m) }
private func spoken(_ at: NSObject) -> (CGRect?, [NSObject]) {
	guard let element = at as? NSAccessibilityProtocol else { return (nil, []) }
	return (element.accessibilityFrame(), element.accessibilityChildren() as? [NSObject] ?? [])
}
#endif
