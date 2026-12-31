// Neon's native bridge (src/platform/native/bridge.h) on SwiftUI. The program edits a tree of models that Yoga has
// placed; SwiftUI is given the ones that show, each at its place. Neon knows what it changed, so SwiftUI observes three
// counters a model and works nothing out: `drawn` when the model itself has to be drawn again, `listed` when a plane holds
// other views than before, `placed` when they stand elsewhere. SwiftUI walks every view it holds at each frame of a scroll, so a plane holds no container and
// nothing far from the screen.
import CoreText
import ImageIO
import SwiftUI
#if os(macOS)
import AppKit
typealias NativeFont = NSFont
#else
#if os(watchOS)
import WatchKit
#endif
import UIKit
typealias NativeFont = UIFont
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

enum ModelKind { case view, text, image, scroll, input, toggle, spinner, foreign }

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
	var size: CGSize {
		switch orientation {
		case .left, .leftMirrored, .right, .rightMirrored: CGSize(width: pixels.height, height: pixels.width)
		default: CGSize(width: pixels.width, height: pixels.height)
		}
	}
}

// What only a TextInput has.
final class Field {
	let multiline: Bool
	var placeholder = ""
	var placeholderColor = Color.gray
	var editable = true
	var secure = false
	var keyboard = ""
	var returnKey = ""
	var corrects: Bool?
	var capitalize = ""
	var blursOnSubmit: Bool
	var maxLength: Int?
	var insets = EdgeInsets()
	var selection: TextSelection?
	var toldSelection = ""
	// A text the limit refused, shown for one update: SwiftUI writes a field again only when its value differs from the last.
	var refused: String?
	// The focus asked for before SwiftUI has made the view.
	var wanted = false
	var focus: ((Bool) -> Void)?
	init(multiline: Bool) { (self.multiline, blursOnSubmit) = (multiline, !multiline) }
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
	@ObservationIgnored var clips = false
	@ObservationIgnored var pressable = false
	@ObservationIgnored var slop = EdgeInsets()
	// A window's own node: what lies in it is on screen.
	@ObservationIgnored var isRoot = false
	@ObservationIgnored var label: String?
	@ObservationIgnored var hint: String?
	@ObservationIgnored var role = ""
	@ObservationIgnored var state: [Substring] = []
	@ObservationIgnored var value = ""
	@ObservationIgnored var hidden = false
	@ObservationIgnored var lines: Int?
	@ObservationIgnored var ellipsis = Text.TruncationMode.tail
	@ObservationIgnored var text = ""
	@ObservationIgnored var runs: [Run] = []
	@ObservationIgnored var spans = ""
	@ObservationIgnored var family = ""
	@ObservationIgnored var color = Color.white
	@ObservationIgnored var size: CGFloat = 17
	@ObservationIgnored var bold = false
	@ObservationIgnored var align = TextAlignment.leading
	@ObservationIgnored var image: Picture?
	@ObservationIgnored var source = ""
	@ObservationIgnored var resizes = "cover"
	@ObservationIgnored var blur: CGFloat = 0
	@ObservationIgnored var field: Field?
	@ObservationIgnored let scroll: ScrollOptions?
	@ObservationIgnored let widget: Widget?
	@ObservationIgnored var modal: Modal?
	#if !os(watchOS)
	@ObservationIgnored var foreign: PlatformView?
	#endif
	@ObservationIgnored var contentSize = CGSize.zero
	@ObservationIgnored var children: [Model] = []
	@ObservationIgnored weak var parent: Model?
	@ObservationIgnored var tag: Int32 = 0
	@ObservationIgnored var offset = CGPoint.zero
	@ObservationIgnored var page = CGPoint.zero
	@ObservationIgnored var jump: ((CGPoint, Bool) -> Void)?
	// The views of this model's plane, once SwiftUI has asked for them.
	@ObservationIgnored var leaves: [Model]?

	// Its children are drawn inside it, in a plane of its own.
	var whole: Bool { kind != .view || modal != nil || isTurned || clips || pressable }
	var shows: Bool { whole || background != nil || label != nil }

	func redraw() { drawn &+= 1 }
	func set<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		self[keyPath: field] = value
		redraw()
	}
	// For a field `whole` or `shows` reads.
	func place<T: Equatable>(_ field: ReferenceWritableKeyPath<Model, T>, _ value: T) {
		if self[keyPath: field] == value { return }
		self[keyPath: field] = value
		redraw()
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
	var speaks: Bool { label != nil || hint != nil || !role.isEmpty || !state.isEmpty || !value.isEmpty || hidden }
}

extension Model {
	func write(_ text: String) {
		self.text = text
		field?.selection = nil
		redraw()
	}

	func tell(_ phase: Int32, _ value: String) { neonControl(tag, phase, value, 0, 0) }
}

// Offsets in UTF-16, as every Apple host counts them.
func selected(_ m: Model, _ field: Field) -> String? {
	guard case .selection(let range)? = field.selection?.indices, range.upperBound <= m.text.endIndex else { return nil }
	return "\(range.lowerBound.utf16Offset(in: m.text)),\(range.upperBound.utf16Offset(in: m.text))"
}
