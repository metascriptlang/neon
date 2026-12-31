import SwiftUI

// src/platform/native/layerMotion.h: opacity (0) and the transform (1: scale x and y, shift x and y, degrees).
extension Model {
	func turn<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		let was = (whole, spot)
		self[keyPath: field] = value
		#if os(watchOS)
		redraw()
		#else
		// What is turned again after it was drawn, comes from elsewhere or cannot be seen yet is on its way.
		if !carries, wasDrawn || shift != .zero || opacity == 0 || scale.width * scale.height == 0 { move() }
		if isMoved { mover?.turn() } else { redraw() }
		#endif
		if whole != was.0 {
			relist(from: parent)
			relist(from: self)
		} else if spot != was.1, plane(parent)?.kind == .scroll {
			relist(from: parent)
		}
	}
	// Within half of what a scroller holds past its edge, so that its list is not worked out at each step.
	private var spot: [CGFloat] { [reach.minX, reach.minY, reach.maxX, reach.maxY].map { ($0 / 64).rounded() } }

	// A node that starts to turn is drawn in another place, where an input would lose the caret. One that holds an input
	// is therefore in a place of its own from the start, as the input is, unless it is a long list, whose plane draws no more than shows.
	func tellInput() {
		guard kind == .input || holdsInput else { return }
		var above = parent
		while let m = above, !m.holdsInput {
			(m.holdsInput, m.decided, above) = (true, false, m.parent)
			// At once and not when the input takes the focus, which it would lose to the change of place.
			relist(from: m.parent)
		}
	}
	func decide(_ plane: Model) {
		if decided { return }
		decided = true
		if kind != .input, !holdsInput || frame.height > plane.frame.height { return }
		carries = true
		if wasDrawn { redraw() }
	}

	// Where it shows in its parent, at any time of its tracks.
	var reach: CGRect {
		#if !os(watchOS)
		if let mover, let swept = mover.swept { return toParent(CGRect(origin: .zero, size: frame.size)).union(swept.offsetBy(dx: frame.minX, dy: frame.minY)) }
		#endif
		return isTurned ? toParent(CGRect(origin: .zero, size: frame.size)) : frame
	}
}

@_cdecl("niLayerWrite") func niLayerWrite(_ view: UnsafeMutableRawPointer, _ property: Int32, _ values: UnsafePointer<Double>, _ count: Int64) {
	let m = model(view)
	#if !os(watchOS)
	m.move()
	#endif
	if property == 0 { return m.turn(\.opacity, values[0]) }
	m.turn(\.scale, CGSize(width: values[0], height: values[1]))
	m.turn(\.shift, CGSize(width: values[2], height: values[3]))
	m.turn(\.degrees, values[4])
}

#if os(watchOS)
// A watch has no layer to give a track to, so the program moves its nodes itself, a frame at a time (src/platform/native/host.ms).
@_cdecl("niHasLayers") func niHasLayers() -> Int32 { 0 }
@_cdecl("niLayerAnimate") func niLayerAnimate(_ view: UnsafeMutableRawPointer, _ property: Int32, _ keyTimes: UnsafePointer<Double>, _ keyCount: Int64, _ values: UnsafePointer<Double>, _ valueCount: Int64, _ durationMs: Double, _ repeatCount: Double, _ autoreverses: Int32, _ startMs: Double, _ offsetMs: Double, _ speed: Double, _ lagMs: Double) { fatalError("neon swiftui host: a watch has no layers") }
@_cdecl("niLayerRemove") func niLayerRemove(_ view: UnsafeMutableRawPointer, _ property: Int32) {}
@_cdecl("niLayerHold") func niLayerHold(_ timeMs: Double) {}
@_cdecl("niLayerPresented") func niLayerPresented(_ view: UnsafeMutableRawPointer, _ component: Int32) -> Double {
	let m = model(view)
	return [m.opacity, m.scale.width, m.scale.height, m.shift.width, m.shift.height, m.degrees][Int(component)]
}
#else
import QuartzCore

final class Track {
	let property: Int32, tuples: [Double], motion: CAKeyframeAnimation
	weak var mover: Mover?
	// Its begin on the motion's clock and its time on it, while niLayerHold holds that clock.
	var begin = 0.0
	var heldAt: Double?
	init(_ property: Int32, _ tuples: [Double], _ motion: CAKeyframeAnimation, _ mover: Mover) { (self.property, self.tuples, self.motion, self.mover) = (property, tuples, motion, mover) }

	var key: String { property == 0 ? "neon.opacity" : "neon.transform" }
	var installed: CAKeyframeAnimation {
		guard let heldAt else { return motion }
		let held = motion.copy() as! CAKeyframeAnimation
		(held.speed, held.timeOffset, held.beginTime) = (0, heldAt, 0)
		return held
	}
	func hold(_ timeMs: Double) { heldAt = niLayerHeldOffset(timeMs, begin, Double(motion.speed), motion.duration, Double(motion.repeatCount), motion.autoreverses ? 1 : 0) }
	var end: Double { motion.beginTime + motion.duration * Double(motion.repeatCount > 0 ? motion.repeatCount : 1) * (motion.autoreverses ? 2 : 1) / Double(motion.speed) }
}

private var heldMs = Double.nan
private var heldTracks: [Track] = []

#if os(macOS)
// AppKit clears a layer's transform when its view enters a window or is resized.
private final class MovingLayer: CALayer {
	override var transform: CATransform3D { get { super.transform } set { if model() !== self { super.transform = newValue } } }
	func turn(_ matrix: CATransform3D) { super.transform = matrix }
}
private final class Turned: NSView {
	override var isFlipped: Bool { true }
	override func makeBackingLayer() -> CALayer { MovingLayer() }
}
#endif

// A node that Pulse may move, or a Modal. SwiftUI runs its own animations on the main thread on macOS, and on iOS as soon as
// anything else has changed, so such a node is drawn by a SwiftUI of its own whose layer Core Animation moves.
final class Mover: PlatformView {
	private unowned let model: Model
	private let drawn: PlatformView
	private(set) var tracks: [Int32: Track] = [:]
	private var built = CGSize.zero
	private(set) var swept: CGRect?

	init(_ model: Model) {
		self.model = model
		let content = LeafView(model: model, moved: true).frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
		#if os(macOS)
		let hosted = NSHostingView(rootView: content)
		(hosted.sizingOptions, hosted.safeAreaRegions, hosted.autoresizingMask) = ([], [], [.width, .height])
		drawn = Turned()
		drawn.wantsLayer = true
		drawn.addSubview(hosted)
		#else
		drawn = MainActor.assumeIsolated { UIHostingConfiguration { content.accessibilityElement(children: .contain).ignoresSafeArea() }.margins(.all, 0).makeContentView() }
		#endif
		super.init(frame: CGRect(origin: .zero, size: model.frame.size))
		#if os(macOS)
		wantsLayer = true
		#endif
		addSubview(drawn)
		fit()
		#if os(iOS)
		// iOS takes every animation away from an app that leaves the screen.
		NotificationCenter.default.addObserver(self, selector: #selector(rehand), name: UIApplication.willEnterForegroundNotification, object: nil)
		#endif
	}
	required init?(coder: NSCoder) { nil }

	#if os(macOS)
	// A layer turns in the coordinates of the one above it, and SwiftUI's own views count from the bottom.
	override var isFlipped: Bool { true }
	override func setFrameSize(_ size: NSSize) {
		super.setFrameSize(size)
		fit()
	}
	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		rehand()
	}
	// AppKit looks for a view where it would be without the transform of a layer above it.
	static func view(under found: (model: Model, local: CGPoint)) -> NSView? {
		var m = found.model, at = found.local
		while !m.isMoved, let parent = m.parent {
			at = m.toParent(CGRect(origin: at, size: .zero)).origin
			(m, at) = (parent, CGPoint(x: at.x - parent.offset.x, y: at.y - parent.offset.y))
		}
		return m.mover?.drawn.hitTest(at)
	}
	private var moving: CALayer { drawn.layer! }
	// AppKit keeps a layer's anchor at its corner, so the matrix itself turns about the middle.
	private var middle: CGPoint { CGPoint(x: built.width / 2, y: built.height / 2) }
	private func fit() {
		drawn.frame = bounds
		let resized = built != bounds.size
		built = bounds.size
		turn()
		guard resized, let track = tracks[1] else { return }
		track.motion.values = frames(track)
		moving.add(track.installed, forKey: track.key)
	}
	#else
	override func layoutSubviews() {
		super.layoutSubviews()
		fit()
	}
	override func didMoveToWindow() {
		super.didMoveToWindow()
		rehand()
	}
	// Touched where it has been moved to.
	override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { drawn.point(inside: convert(point, to: drawn), with: event) }
	private var moving: CALayer { drawn.layer }
	private let middle = CGPoint.zero
	private func fit() {
		if drawn.bounds.size == bounds.size { return }
		(drawn.bounds.size, drawn.center) = (bounds.size, CGPoint(x: bounds.midX, y: bounds.midY))
		turn()
	}
	#endif

	// No animation of the system's own runs on a view's layer, so this needs no transaction.
	func turn() {
		let matrix = matrix(model.scale.width, model.scale.height, model.shift.width, model.shift.height, model.degrees)
		#if os(macOS)
		drawn.alphaValue = model.opacity
		(moving as! MovingLayer).turn(matrix)
		#else
		drawn.alpha = model.opacity
		// Through the view and not its layer, so that UIKit tells SwiftUI that what a screen reader is shown has moved.
		drawn.transform3D = matrix
		#endif
	}

	private func matrix(_ sx: Double, _ sy: Double, _ x: Double, _ y: Double, _ degrees: Double) -> CATransform3D {
		CATransform3DMakeAffineTransform(CGAffineTransform(translationX: middle.x + x, y: middle.y + y).rotated(by: degrees * .pi / 180).scaledBy(x: sx, y: sy).translatedBy(x: -middle.x, y: -middle.y))
	}
	private func frames(_ track: Track) -> [Any] {
		if track.property == 0 { return track.tuples }
		return stride(from: 0, to: track.tuples.count, by: 5).map { at in
			let v = Array(track.tuples[at..<at + 5])
			return NSValue(caTransform3D: matrix(v[0], v[1], v[2], v[3], v[4]))
		}
	}

	func give(_ track: Track) {
		take(track.property)
		track.motion.values = frames(track)
		tracks[track.property] = track
		moving.add(track.installed, forKey: track.key)
		sweep()
	}
	func take(_ property: Int32) {
		guard let track = tracks.removeValue(forKey: property) else { return }
		heldTracks.removeAll { $0 === track }
		moving.removeAnimation(forKey: track.key)
		sweep()
	}
	func hold(_ track: Track, _ timeMs: Double) {
		let was = track.heldAt
		track.hold(timeMs)
		if track.heldAt != was { moving.add(track.installed, forKey: track.key) }
	}
	var now: Double { moving.convertTime(CACurrentMediaTime(), from: nil) }

	// Core Animation drops a layer's animations when its view leaves the window: each goes on from where it would be by now.
	@objc private func rehand() {
		if window == nil { return }
		arrive()
		for (property, track) in tracks {
			if track.heldAt == nil, now >= track.end { tracks[property] = nil } else if moving.animation(forKey: track.key) == nil { moving.add(track.installed, forKey: track.key) }
		}
	}

	private func arrive() {
		guard let modal = model.modal, !modal.arrived else { return }
		modal.arrived = true
		guard ["fade", "slide"].contains(modal.arrives) else { return }
		let fades = modal.arrives == "fade", arrival = CABasicAnimation(keyPath: fades ? "opacity" : "transform.translation.y")
		(arrival.fromValue, arrival.toValue, arrival.isAdditive) = (fades ? -1 : model.frame.height, 0, true)
		#if os(macOS)
		let pace: CAMediaTimingFunctionName = fades ? .default : .linear
		#else
		let pace: CAMediaTimingFunctionName = .easeInEaseOut
		#endif
		(arrival.duration, arrival.timingFunction) = (0.3, CAMediaTimingFunction(name: pace))
		moving.add(arrival, forKey: "neon.arrival")
	}

	private func sweep() {
		guard let tuples = tracks[1]?.tuples else { return swept = nil }
		let half = CGSize(width: model.frame.width / 2, height: model.frame.height / 2)
		swept = stride(from: 0, to: tuples.count, by: 5).reduce(CGRect.null) { all, at in
			let far = hypot(half.width * tuples[at], half.height * tuples[at + 1])
			return all.union(CGRect(x: half.width + tuples[at + 2] - far, y: half.height + tuples[at + 3] - far, width: 2 * far, height: 2 * far))
		}
	}

	func presented(_ component: Int32) -> Double {
		let shown = moving.presentation() ?? moving, t = shown.transform, scale = hypot(t.m11, t.m12)
		return switch component {
		case 0: Double(shown.opacity)
		case 1: scale
		case 2: scale > 0 ? (t.m11 * t.m22 - t.m12 * t.m21) / scale : 0
		case 3: middle.x * t.m11 + middle.y * t.m21 + t.m41 - middle.x
		case 4: middle.x * t.m12 + middle.y * t.m22 + t.m42 - middle.y
		case 5: atan2(t.m12, t.m11) * 180 / .pi
		default: fatalError("neon swiftui host: layer component \(component) is out of range")
		}
	}
}

extension Model {
	// Pulse writes a node it may move as soon as it is made, so it is drawn this way from the start.
	func move() {
		if isMoved { return }
		isMoved = true
		redraw()
		relist(from: parent)
		relist(from: self)
	}
	var moving: Mover {
		if let mover { return mover }
		let made = Mover(self)
		mover = made
		return made
	}
}

@_cdecl("niHasLayers") func niHasLayers() -> Int32 { 1 }
// For a check (examples/layerMotion/harness.m): its first subview is what moves.
@_cdecl("neonMover") func neonMover(_ view: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? { model(view).mover.map { Unmanaged.passUnretained($0).toOpaque() } }

@_cdecl("niLayerAnimate") func niLayerAnimate(_ view: UnsafeMutableRawPointer, _ property: Int32, _ keyTimes: UnsafePointer<Double>, _ keyCount: Int64, _ values: UnsafePointer<Double>, _ valueCount: Int64, _ durationMs: Double, _ repeatCount: Double, _ autoreverses: Int32, _ startMs: Double, _ offsetMs: Double, _ speed: Double, _ lagMs: Double) {
	guard keyCount >= 2, valueCount == keyCount * (property == 0 ? 1 : 5), durationMs > 0, speed > 0 else { fatalError("neon swiftui host: niLayerAnimate: the keys, the values, the duration or the speed are wrong") }
	let m = model(view)
	m.move()
	let mover = m.moving
	let motion = CAKeyframeAnimation(keyPath: property == 0 ? "opacity" : "transform"), held = !heldMs.isNaN
	motion.keyTimes = UnsafeBufferPointer(start: keyTimes, count: Int(keyCount)).map { NSNumber(value: $0) }
	motion.calculationMode = .linear
	(motion.duration, motion.autoreverses, motion.speed, motion.fillMode) = (durationMs / 1000, autoreverses != 0, Float(speed), .backwards)
	var begin = 0.0, offset = 0.0, repeats = 0.0
	niLayerPlan(held ? heldMs / 1000 : mover.now, startMs, offsetMs, speed, lagMs, motion.duration, repeatCount, autoreverses, held ? 1 : 0, &begin, &offset, &repeats)
	(motion.beginTime, motion.timeOffset, motion.repeatCount) = (begin, offset, Float(repeats))
	let track = Track(property, Array(UnsafeBufferPointer(start: values, count: Int(valueCount))), motion, mover)
	if held {
		track.begin = begin
		track.hold(heldMs)
	}
	mover.give(track)
	if held { heldTracks.append(track) }
	relist(from: m.parent)
}
@_cdecl("niLayerRemove") func niLayerRemove(_ view: UnsafeMutableRawPointer, _ property: Int32) { model(view).mover?.take(property) }
@_cdecl("niLayerHold") func niLayerHold(_ timeMs: Double) {
	heldMs = timeMs
	if timeMs.isNaN { return heldTracks = [] }
	heldTracks.removeAll { $0.mover == nil }
	for track in heldTracks { track.mover?.hold(track, timeMs) }
}
@_cdecl("niLayerPresented") func niLayerPresented(_ view: UnsafeMutableRawPointer, _ component: Int32) -> Double {
	let m = model(view)
	return m.mover?.presented(component) ?? [m.opacity, m.scale.width, m.scale.height, m.shift.width, m.shift.height, m.degrees][Int(component)]
}
#endif
