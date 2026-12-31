import SwiftUI

#if !os(iOS)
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
		if name.hasPrefix("a11y.") { return spokenAnswer(name, arg) }
		fatalError("neon swiftui host: Ion answers \"\(name)\" on a Mac")
		#endif
	}
}
#endif

