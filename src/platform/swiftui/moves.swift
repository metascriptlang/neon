#if os(macOS)
import SwiftUI

// A drag and a scroll are told once a frame, before the frame the program asked for (docs/SCHEDULING.md, Input); every
// other event first tells what waits. src/platform/macos/bridge.m drainInputs.
struct Move {
	// None for the mouse.
	weak var scroller: Model?
	let isScroll: Bool, tag: Int32, at: CGPoint, time: Double

	func follows(_ last: Move?) -> Bool { last?.isScroll == isScroll && last?.tag == tag }
	func tell() {
		if !isScroll { return touchMoved(at, time) }
		if let scroller, scroller.tag == tag, scroller.root.isRoot { scroller.tellScroll(.moved, at) }
	}
}

private var waiting: [Move] = []
private var isTelling = false, hasStopped = false

func tellLater(_ move: Move) {
	if hasStopped || move.tag == 0 { return }
	if move.follows(waiting.last) { waiting.removeLast() }
	waiting.append(move)
	neonWake()
}
func dropDrags() { waiting.removeAll { !$0.isScroll } }

@_cdecl("neonTellMoves") func tellMoves() {
	if isTelling { return }
	isTelling = true
	defer { isTelling = false }
	let due = waiting
	waiting = []
	for move in due where !hasStopped { move.tell() }
}
@_cdecl("neonMovesWait") func movesWait() -> Bool { !waiting.isEmpty }
@_cdecl("neonStopMoves") func stopMoves() {
	hasStopped = true
	waiting = []
}
func startMoves() { hasStopped = false }
#endif
