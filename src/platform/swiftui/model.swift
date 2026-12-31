// Neon's native bridge (src/platform/native/bridge.h) on SwiftUI. The program edits a tree of models that Yoga has
// placed; SwiftUI is given the ones that show, each at its place. Neon knows what it changed, so SwiftUI observes three
// counters a model and works nothing out: `drawn` when the model itself has to be drawn again, `listed` when a plane holds
// other views than before, `placed` when they stand elsewhere. SwiftUI walks every view it holds at each frame of a scroll, so a plane holds no container and
// nothing far from the screen.
#if !os(watchOS)
import CoreImage.CIFilterBuiltins
#endif
import CoreText
import ImageIO
import SwiftUI
#if os(macOS)
import AppKit
typealias NativeFont = NSFont
typealias NativeColor = NSColor
#else
#if os(watchOS)
import WatchKit
#endif
import UIKit
typealias NativeFont = UIFont
typealias NativeColor = UIColor
extension NSString { typealias DrawingOptions = NSStringDrawingOptions }
#endif

// One stretch of a text in a style of its own, and the tag a tap on it goes to.
struct Run: Equatable {
	let text: String, color: Color?, font: CTFont, underlined: Bool, struck: Bool, tag: Int32
}

func face(_ family: String, _ size: CGFloat, _ bold: Bool, _ italic: Bool) -> CTFont {
	if family.isEmpty || family == "monospace" {
		let weight: NativeFont.Weight = bold ? .bold : .regular
		let system = family.isEmpty ? NativeFont.systemFont(ofSize: size, weight: weight) : NativeFont.monospacedSystemFont(ofSize: size, weight: weight)
		return italic ? CTFontCreateCopyWithSymbolicTraits(system, 0, nil, .traitItalic, .traitItalic) ?? system : system
	}
	if let declared = neonDeclaredFont(family, size, bold, italic) { return declared }
	guard let installed = NativeFont(name: family, size: size) else { fatalError("neon swiftui host: fontFamily \"\(family)\" names no installed font") }
	let traits: CTFontSymbolicTraits = [bold ? .traitBold : [], italic ? .traitItalic : []]
	return traits.isEmpty ? installed : CTFontCreateCopyWithSymbolicTraits(installed, 0, nil, traits, traits) ?? installed
}

// What only a Switch or an ActivityIndicator has.
final class Widget {
	var on = false
	// What the person flipped the switch to, shown until the program has answered.
	var flipped: Bool?
	var enabled = true
	var tint: Color?
	var offTint: Color?
	var spins = true
	var staysWhenStopped = false
	var isGone: Bool { !spins && !staysWhenStopped }
	var thumb: Color?
}

// What only a Modal has.
final class Modal {
	var arrives = ""
	var arrived = false
}

// What only a ScrollView has.
final class ScrollOptions {
	var horizontal = false
	var enabled = true
	var showsHorizontal = true
	var showsVertical = true
	var pages = false
	var dismisses = ""
	var refreshes = false
	var refreshing = false { didSet { if !refreshing { settled?.resume(); settled = nil } } }
	var settled: CheckedContinuation<Void, Never>?
}

enum ModelKind { case view, text, image, svg, scroll, input, toggle, spinner, foreign, accessory }

final class Picture {
	let pixels: CGImage, orientation: Image.Orientation
	init?(_ file: Data) {
		guard let source = CGImageSourceCreateWithData(file as CFData, nil), let pixels = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
		let kept = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
		self.pixels = pixels
		orientation = switch (kept?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) {
		case .upMirrored: .upMirrored
		case .down: .down
		case .downMirrored: .downMirrored
		case .left: .left
		case .leftMirrored: .leftMirrored
		case .right: .right
		case .rightMirrored: .rightMirrored
		default: .up
		}
	}
	#if os(watchOS)
	func blurred(_ radius: CGFloat) -> CGImage { pixels }
	#else
	private var blur: (radius: CGFloat, pixels: CGImage)?
	// Blurred in its own pixels, as the older hosts do, and once.
	func blurred(_ radius: CGFloat) -> CGImage {
		if radius <= 0 { return pixels }
		if let blur, blur.radius == radius { return blur.pixels }
		let clear = CIImage(cgImage: pixels), filter = CIFilter.gaussianBlur()
		(filter.inputImage, filter.radius) = (clear.clampedToExtent(), Float(radius))
		let made = filter.outputImage.flatMap { CIContext().createCGImage($0, from: clear.extent) } ?? pixels
		blur = (radius, made)
		return made
	}
	#endif
	var size: CGSize {
		switch orientation {
		case .left, .leftMirrored, .right, .rightMirrored: CGSize(width: pixels.height, height: pixels.width)
		default: CGSize(width: pixels.width, height: pixels.height)
		}
	}
}

@Observable
final class Model {
	private(set) var drawn = 0
	var listed = 0
	var placed = 0
	@ObservationIgnored let kind: ModelKind
	@ObservationIgnored var frame = CGRect.zero
	@ObservationIgnored var background: Color?
	@ObservationIgnored var radius: CGFloat = 0
	@ObservationIgnored var opacity = 1.0
	@ObservationIgnored var scale = CGSize(width: 1, height: 1)
	@ObservationIgnored var shift = CGSize.zero
	@ObservationIgnored var degrees = 0.0
	// Drawn by a SwiftUI of its own, in a layer that is turned instead of the node (motion.swift).
	@ObservationIgnored var isMoved = false
	@ObservationIgnored var wasDrawn = false
	@ObservationIgnored var holdsInput = false
	// Whole for good because of an input in it: showing decides it once.
	@ObservationIgnored var carries = false
	@ObservationIgnored var decided = false
	@ObservationIgnored var clips = false
	@ObservationIgnored var pressable = false
	@ObservationIgnored var slop = EdgeInsets()
	// A window's own node: what lies in it is on screen.
	@ObservationIgnored var isRoot = false
	// The accessibility props as they were given, by name (speech.swift).
	@ObservationIgnored var spoken: [String: String] = [:]
	#if os(macOS)
	@ObservationIgnored var speaker: Speaker?
	#else
	@ObservationIgnored var hear: (() -> Void)?
	#endif
	@ObservationIgnored var lines: Int?
	@ObservationIgnored var ellipsis = "tail"
	@ObservationIgnored var text = ""
	@ObservationIgnored var runs: [Run] = []
	@ObservationIgnored var spans = ""
	@ObservationIgnored var family = ""
	#if os(macOS)
	@ObservationIgnored var color = Color.black
	#else
	@ObservationIgnored var color = Color.white
	#endif
	@ObservationIgnored var size: CGFloat = 17
	@ObservationIgnored var bold = false
	// How far below its top a text is drawn: UIKit's label stands in the middle of a height that layout has rounded up.
	@ObservationIgnored var sinks: CGFloat = 0
	@ObservationIgnored var aligned = "auto"
	@ObservationIgnored var direction = NSWritingDirection.natural
	@ObservationIgnored var image: Picture?
	@ObservationIgnored var source = ""
	@ObservationIgnored var resizes = "cover"
	@ObservationIgnored var blur: CGFloat = 0
	@ObservationIgnored var displayList: [String] = []
	#if os(watchOS)
	@ObservationIgnored var field: Field?
	#endif
	@ObservationIgnored let scroll: ScrollOptions?
	@ObservationIgnored let widget: Widget?
	@ObservationIgnored var modal: Modal?
	#if os(watchOS)
	@ObservationIgnored var jumps: ((CGPoint, Bool) -> Void)?
	@ObservationIgnored var area: Area?
	#else
	@ObservationIgnored var foreign: PlatformView?
	// What draws the children of an InputAccessoryView, above the keyboard.
	@ObservationIgnored var inside: AnyObject?
	@ObservationIgnored var mover: Mover?
	@ObservationIgnored var scroller: ScrollBox?
	// The scroller's view that shows this node.
	@ObservationIgnored weak var rows: RowsView?
	#endif
	@ObservationIgnored var contentSize = CGSize.zero
	@ObservationIgnored var children: [Model] = []
	@ObservationIgnored weak var parent: Model?
	@ObservationIgnored var tag: Int32 = 0
	@ObservationIgnored var offset = CGPoint.zero
	@ObservationIgnored var page = CGPoint.zero
	// The views of this model's plane, once SwiftUI has asked for them.
	@ObservationIgnored var leaves: [Model]?

	// A piece of a scroller's content small enough to come and go as one (planes.swift showing).
	@ObservationIgnored var row = false

	// Its children are drawn inside it, in a plane of its own.
	var whole: Bool { kind != .view || row || isTurned || isSpecial }
	var isSpecial: Bool { modal != nil || clips || pressable || isMoved || carries || gathers }
	var shows: Bool { whole || background != nil }
	// The side its words were last placed by.
	@ObservationIgnored var placedSide: TextAlignment?

	func redraw() {
		drawn &+= 1
		if kind == .text, side != placedSide { relist(from: parent) }
	}
	func set<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		self[keyPath: field] = value
		redraw()
	}
	// For a field `whole` or `shows` reads.
	func place<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		let was = (whole, shows)
		self[keyPath: field] = value
		redraw()
		if (whole, shows) == was { return }
		relist(from: parent)
		relist(from: self)
	}

	init(_ kind: ModelKind) {
		self.kind = kind
		scroll = kind == .scroll ? ScrollOptions() : nil
		widget = kind == .toggle || kind == .spinner ? Widget() : nil
	}

	var isTurned: Bool { opacity != 1 || degrees != 0 || scale != CGSize(width: 1, height: 1) || shift != .zero }
	var native: CTFont { face(family, size, bold, false) }
}

extension Model {
	func tell(_ phase: Int32, _ value: String) { neonControl(tag, phase, value, 0, 0) }
}
