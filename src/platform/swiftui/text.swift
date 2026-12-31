import CoreText
import SwiftUI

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

var measured = CGSize.zero
@_cdecl("niMeasureText") func niMeasureText(_ view: UnsafeMutableRawPointer, _ maxWidth: Float) {
	let m = model(view)
	if m.kind == .toggle { return measured = MainActor.assumeIsolated { switchSize } }
	if m.kind == .input { return measured = inputSize(m, CGFloat(maxWidth)) }
	let size = fit(m.lettered, CGFloat(maxWidth), m.lines)
	measured = CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
	#if os(iOS)
	m.sinks = (measured.height - size.height) / 2
	#endif
}
extension Model {
	var lettered: NSAttributedString {
		let all = NSMutableAttributedString()
		for run in runs { all.append(NSAttributedString(string: run.text, attributes: [.font: run.font])) }
		if runs.isEmpty { all.append(NSAttributedString(string: text, attributes: [.font: native])) }
		let lines = NSMutableParagraphStyle()
		// How UIKit's label and SwiftUI's Text break a line, and a paragraph style does not by itself.
		lines.lineBreakStrategy = .standard
		(lines.alignment, lines.baseWritingDirection) = (alignment, direction)
		all.addAttribute(.paragraphStyle, value: lines, range: NSRange(location: 0, length: all.length))
		return all
	}
	var alignment: NSTextAlignment {
		switch aligned {
		case "left": .left
		case "center": .center
		case "right": .right
		case "justify": .justified
		default: .natural
		}
	}
	var align: TextAlignment {
		switch aligned {
		case "left": .leading
		case "center": .center
		case "right": .trailing
		default: direction == .rightToLeft || direction == .natural && isMirrored ? .trailing : .leading
		}
	}
}
// The app is laid out from the right.
let isMirrored = NSParagraphStyle.defaultWritingDirection(forLanguage: nil) == .rightToLeft
// SwiftUI has no measure outside a layout but the renderer's. An iPhone's switch draws 2 points past what SwiftUI lays out.
@MainActor let switchSize: CGSize = {
	#if os(iOS)
	return UISwitch().sizeThatFits(.zero)
	#else
	var size = CGSize.zero
	ImageRenderer(content: Toggle(isOn: .constant(true)) { EmptyView() }.labelsHidden().toggleStyle(.switch).fixedSize()).render { made, _ in size = made }
	return size
	#endif
}()
// SwiftUI draws a Text with the string drawing of UIKit and AppKit, so that is what measures it.
let inLines: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
func fit(_ text: NSAttributedString, _ width: CGFloat, _ lines: Int?) -> CGSize {
	func measured(_ text: NSAttributedString, _ height: CGFloat = .greatestFiniteMagnitude) -> CGSize { text.boundingRect(with: CGSize(width: width, height: height), options: inLines, context: nil).size }
	// The height of the lines that may show: all are as tall as each other in one font, whatever the script.
	func most(_ lines: Int) -> CGFloat {
		let whole = NSRange(location: 0, length: text.length)
		var same = NSRange()
		_ = text.attribute(.font, at: 0, longestEffectiveRange: &same, in: whole)
		if same == whole { return measured(NSAttributedString(string: "x", attributes: text.attributes(at: 0, effectiveRange: nil))).height * CGFloat(lines) }
		let set = CTFrameGetLines(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 1e6), transform: nil), nil)) as! [CTLine]
		if set.count <= lines { return .greatestFiniteMagnitude }
		return measured(text.attributedSubstring(from: NSRange(location: 0, length: CTLineGetStringRange(set[lines]).location))).height
	}
	#if !os(macOS)
	if text.length == 0 { return .zero }
	#endif
	var size = measured(text)
	if let lines, text.length > 0, case let most = most(lines) + 0.5, size.height > most {
		size = measured(text, most)
		size.width = lines == 1 ? cut(text, width) : width
	}
	return size
}
// How wide a line that is cut asks to be: a label of UIKit's takes all it may have, one of AppKit's what it then shows.
private func cut(_ text: NSAttributedString, _ width: CGFloat) -> CGFloat {
	let first = NSMutableAttributedString(attributedString: text), end = first.mutableString.range(of: "\n").location
	if end != NSNotFound { first.replaceCharacters(in: NSRange(location: end, length: text.length - end), with: "\u{2026}") }
	let whole = first.size().width
	if whole <= width { return whole }
	#if os(macOS)
	let letters = NSTextStorage(attributedString: first), set = NSLayoutManager(), box = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
	(box.lineFragmentPadding, box.maximumNumberOfLines, box.lineBreakMode) = (0, 1, .byTruncatingTail)
	set.addTextContainer(box)
	letters.addLayoutManager(set)
	return set.boundingRect(forGlyphRange: set.glyphRange(for: box), in: box).width
	#else
	return width
	#endif
}
@_cdecl("niMeasuredW") func niMeasuredW() -> Float { Float(measured.width) }
@_cdecl("niMeasuredH") func niMeasuredH() -> Float { Float(measured.height) }

// Records split by 0x1e, fields by 0x1f: text, colour, size, bold, italic, underline, line-through, press tag.
func setSpans(_ m: Model, _ spans: String) {
	m.spans = spans
	m.runs = spans.split(separator: "\u{1e}").compactMap { record in
		let f = record.split(separator: "\u{1f}", omittingEmptySubsequences: false)
		guard f.count == 8 else { return nil }
		return Run(text: String(f[0]), color: cssColor(String(f[1])), font: face(m.family, CGFloat(Double(f[2]) ?? 17), f[3] == "1", f[4] == "1"), underlined: f[5] == "1", struck: f[6] == "1", tag: Int32(f[7]) ?? 0)
	}
	m.text = m.runs.map(\.text).joined()
	m.redraw()
}

// What SwiftUI's Text cannot do: lines that fill the width, and a last line cut without an ellipsis.
struct Lettered: View {
	let model: Model
	var body: some View {
		let _ = model.drawn, text = NSMutableAttributedString(attributedString: model.lettered), plain = NativeColor(model.color)
		text.addAttribute(.foregroundColor, value: plain, range: NSRange(location: 0, length: text.length))
		let clips = model.ellipsis == "clip"
		if clips, model.lines == 1 {
			// One line that runs on past the edge, not the words that fit.
			let line = NSMutableParagraphStyle()
			(line.lineBreakMode, line.alignment, line.baseWritingDirection) = (.byClipping, model.alignment, model.direction)
			text.addAttribute(.paragraphStyle, value: line, range: NSRange(location: 0, length: text.length))
		}
		var at = 0
		for run in model.runs {
			let range = NSRange(location: at, length: run.text.utf16.count)
			if let color = run.color { text.addAttribute(.foregroundColor, value: NativeColor(color), range: range) }
			if run.underlined { text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
			if run.struck { text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
			at += range.length
		}
		return Canvas { context, size in
			context.withCurrent { _ in text.draw(with: CGRect(origin: .zero, size: size), options: clips ? .usesLineFragmentOrigin : inLines, context: nil) }
		}
		.accessibilityElement()
		.accessibilityLabel(Text(verbatim: model.text))
	}
}
