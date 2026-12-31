#if os(watchOS)
import SwiftUI

func answerOnWatch(_ name: String, _ arg: String) -> String {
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
				tellApp(dialog.sheet ? .actionSheet : .alert, dialog.id, String(choice.id))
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
				let said = on ? "1" : "0"
				if name == "screenReader" { tellApp(.screenReader, said) } else if name == "reduceMotion" { tellApp(.reduceMotion, said) } else { tellApp(.setting, name + "Changed", said) }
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
