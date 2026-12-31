import SwiftUI

struct Dialog: Identifiable {
	struct Choice: Identifiable { let id: Int, name: String, role: ButtonRole? }
	let id: String, title: String, message: String, choices: [Choice]
}

// What the program asks of the app, and what the window last said of itself.
@Observable final class AppDesk {
	var dialogs: [Dialog] = []
	@ObservationIgnored var phase = "active"
	@ObservationIgnored var shown = false
	// The URL that started the app: one that comes before the app was ever active.
	@ObservationIgnored var launchedBy = ""
	@ObservationIgnored var pixels = 1.0
	@ObservationIgnored var letters = 1.0
	@ObservationIgnored var screen = CGSize.zero
}
let desk = AppDesk()
let fieldMark = "\u{1f}", recordMark = "\u{1e}"

@_cdecl("neonAppCall") func neonAppCall(_ name: UnsafePointer<CChar>, _ arg: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? { strdup(answer(String(cString: name), String(cString: arg))) }
func answer(_ name: String, _ arg: String) -> String {
	switch name {
	case "platform":
		let version = ProcessInfo.processInfo.operatingSystemVersion
		return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
	case "isPad":
		#if os(iOS)
		return UIDevice.current.userInterfaceIdiom == .pad ? "1" : "0"
		#else
		return "0"
		#endif
	case "pixelRatio": return "\(desk.pixels)"
	case "fontScale": return "\(desk.letters)"
	case "screen": return "\(desk.screen.width)\(fieldMark)\(desk.screen.height)"
	case "appState": return desk.phase
	case "keyboard.dismiss": for now in typing { focus(now, false) }
	case "exitApp": break
	case "linking.initial": return desk.launchedBy
	case "linking.canOpen": return opens(arg) ? "1" : "0"
	case "linking.open":
		guard opens(arg), let url = URL(string: arg) else { return "0" }
		open(url)
		return "1"
	#if os(iOS)
	case "linking.settings":
		open(URL(string: UIApplication.openSettingsURLString)!)
		return "1"
	#endif
	case "a11y.announce": AccessibilityNotification.Announcement(arg).post()
	case "alert":
		let records = arg.components(separatedBy: recordMark), head = records[0].components(separatedBy: fieldMark)
		desk.dialogs.append(Dialog(id: head[0], title: head[1], message: head[2], choices: records.dropFirst().enumerated().map { at, record in
			let button = record.components(separatedBy: fieldMark)
			return .init(id: at, name: button[0], role: button[1] == "cancel" ? .cancel : button[1] == "destructive" ? .destructive : nil)
		}))
	case "image.size":
		let asked = arg.components(separatedBy: fieldMark)
		func tell(_ picture: Picture?, _ failure: String) {
			neonAppEvent(8, [asked[0], "\(picture?.pixels.width ?? 0)", "\(picture?.pixels.height ?? 0)", failure].joined(separator: fieldMark))
		}
		if let kept = pictures.object(forKey: asked[1] as NSString) { DispatchQueue.main.async { tell(kept, "") } } else { fetch(asked[1], tell) }
	default: unwritten("app call " + name)
	}
	return ""
}

// A watch opens calls and messages alone, and a Mac answers for every URL some app takes.
func opens(_ link: String) -> Bool {
	guard let url = URL(string: link), let scheme = url.scheme else { return false }
	#if os(watchOS)
	return ["tel", "sms"].contains(scheme)
	#elseif os(iOS)
	return !scheme.isEmpty && UIApplication.shared.canOpenURL(url)
	#else
	return !scheme.isEmpty && NSWorkspace.shared.urlForApplication(toOpen: url) != nil
	#endif
}
func open(_ url: URL) {
	#if os(watchOS)
	WKApplication.shared().openSystemURL(url)
	#elseif os(iOS)
	UIApplication.shared.open(url)
	#else
	NSWorkspace.shared.open(url)
	#endif
}

struct Dialogs: ViewModifier {
	func body(content: Content) -> some View {
		let shown = desk.dialogs.first
		content.alert(Text(verbatim: shown?.title ?? ""), isPresented: Binding(get: { shown != nil }, set: { _ in }), presenting: shown) { dialog in
			ForEach(dialog.choices) { choice in
				Button(role: choice.role) {
					desk.dialogs.removeAll { $0.id == dialog.id }
					neonAppEvent(2, dialog.id + fieldMark + String(choice.id))
				} label: { Text(verbatim: choice.name) }
			}
		} message: { if !$0.message.isEmpty { Text(verbatim: $0.message) } }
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
