import SwiftUI

// What this host tells the program itself, by the numbers of src/platform/native/bridge.h and app.h.
enum TouchPhase: Int32 { case down, up, press, cancel, move }
enum ScrollPhase: Int32 { case moved, beginDrag, endDrag, beginMomentum, endMomentum, refresh }
enum ControlPhase: Int32 { case text, focus, blur, submit, value, load, error, close, action = 15 }
enum AppEvent: Int32 { case state, alert = 2, screenReader, url, reduceMotion = 7, imageSize, setting = 15, actionSheet }

let fieldMark = "\u{1f}", recordMark = "\u{1e}"
func tellApp(_ event: AppEvent, _ fields: String...) { neonAppEvent(event.rawValue, fields.joined(separator: fieldMark)) }

func tellTouch(_ tag: Int32, _ phase: TouchPhase, _ at: CGPoint, _ time: Double) { neonTouch(tag, phase.rawValue, Float(at.x), Float(at.y), time) }
var systemTime: Double { ProcessInfo.processInfo.systemUptime * 1000 }

extension Model {
	// Nothing for a node that no longer has a tag: a picture may come after its node has gone.
	func tell(_ phase: ControlPhase, _ value: String, _ size: CGSize = .zero) {
		if tag != 0 { neonControl(tag, phase.rawValue, value, Float(size.width), Float(size.height)) }
	}
	func tellScroll(_ phase: ScrollPhase, _ at: CGPoint? = nil) {
		let at = at ?? offset
		if tag != 0 { neonScrolled(tag, phase.rawValue, Float(at.x), Float(at.y), Float(frame.width), Float(frame.height), Float(contentSize.width), Float(contentSize.height)) }
	}
	// A phase with no finger to say where: at the middle.
	func touch(_ phase: TouchPhase, _ tag: Int32) {
		let place = placeInWindow(self) ?? .zero
		tellTouch(tag, phase, CGPoint(x: place.midX, y: place.midY), systemTime)
	}
	func press(_ tag: Int32) { for phase in [TouchPhase.down, .up, .press] { touch(phase, tag) } }
}
