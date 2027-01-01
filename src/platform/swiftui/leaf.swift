import SwiftUI

struct LeafView: View {
	let model: Model
	// Drawn inside its mover, which turns it.
	var moved = false

	var body: some View {
		let _ = model.drawn
		let _ = model.wasDrawn = true
		switch model.plain {
		case .box: outline.fill(model.background ?? .clear)
		case .row: Plane(model: model).background(model.background ?? .clear, in: outline)
		case .words: plainWords
		case .asideWords: Aside(align: model.align) { plainWords }
		case nil: if moved { described } else { turned }
		}
	}

	private var plainWords: some View {
		Text(verbatim: model.text).font(Font(model.native)).foregroundStyle(model.color).transformEnvironment(\.self) { given in
			(given.multilineTextAlignment, given.lineLimit, given.truncationMode) = (model.align, model.lines, model.truncation)
		}
	}

	@ViewBuilder private var turned: some View {
		#if !os(watchOS)
		// A row's view that goes to another row takes that row's mover in place of its own.
		if model.modal != nil { ForeignView(view: model.moving).id(model).standing(model) } else if model.isMoved { ForeignView(view: model.moving).id(model) } else { turnedHere }
		#else
		turnedHere
		#endif
	}

	@ViewBuilder private var turnedHere: some View {
		if model.isTurned && !model.slides || model.carries {
			described
				.scaleEffect(model.scale)
				.rotationEffect(.degrees(model.degrees))
				.compositingGroup() // one opacity for all it holds
				.opacity(model.opacity)
				.offset(model.shift)
		} else {
			described
		}
	}

	@ViewBuilder private var described: some View { if model.speaks { painted.modifier(Spoken(model: model)) } else { painted } }

	private var outline: RoundedRectangle { RoundedRectangle(cornerRadius: model.radius, style: .circular) }

	@ViewBuilder private var painted: some View {
		switch (model.background, model.clips) {
		case _ where model.widget?.isGone == true: Color.clear
		case _ where !model.gradients.isEmpty:
			let under = ShadesView(model: model, size: model.frame.size).clipShape(outline)
			if !model.whole { under } else if model.clips { content.background { under }.clipShape(outline) } else { content.background { under } }
		case (let color?, _) where !model.whole: outline.fill(color)
		case (nil, false): content
		case (let color?, false): content.background(color, in: outline)
		case (nil, true): content.clipShape(outline)
		case (let color?, true): content.background(color).clipShape(outline)
		}
	}

	// One view in every case: Placed pairs the views with the models in order, so an empty one would shift all after it.
	@ViewBuilder private var content: some View {
		switch model.kind {
		case .text where model.aligned == "justify" || model.ellipsis == "clip":
			Lettered(model: model)
		case .text:
			let styled = words
				.font(Font(model.native))
				.foregroundStyle(model.color)
				.multilineTextAlignment(model.align)
				.lineLimit(model.lines)
				.truncationMode(model.truncation)
			if model.align == .leading { styled.fixedSize(horizontal: false, vertical: true) } else { Aside(align: model.align) { styled } }
		case .image:
			if let picture = model.image {
				resized(Image(decorative: picture.blurred(model.blur), scale: 1, orientation: picture.orientation))
					#if os(watchOS)
					.blur(radius: model.blur * model.frame.width / picture.size.width, opaque: model.blur > 0)
					#endif
					.frame(width: model.frame.width, height: model.frame.height)
					.clipShape(outline)
					.contentShape(outline)
			} else {
				Color.clear
			}
		case .scroll:
			#if os(watchOS)
			ScrollerView(model: model)
			#else
			ForeignView(view: model.box)
			#endif
		#if os(watchOS)
		case .input:
			FieldView(model: model, field: model.field!)
		#endif
		case .toggle:
			SwitchView(model: model, widget: model.widget!, drawn: model.drawn).disabled(!model.widget!.enabled).environment(\.layoutDirection, isMirrored ? .rightToLeft : .leftToRight)
		case .svg:
			SvgView(model: model)
		case .spinner:
			#if os(macOS)
			Color.clear
			#else
			SpinnerView(widget: model.widget!, drawn: model.drawn)
			#endif
		#if os(watchOS)
		case .view where model.pressable:
			Button { model.touch(.press, model.tag) } label: { Plane(model: model).contentShape(Rectangle()) }
				.buttonStyle(PressStyle { model.touch($0 ? .down : .up, model.tag) })
		#endif
		#if os(watchOS)
		case .foreign: AreaView(model: model, area: model.area!)
		case .accessory: Color.clear
		#else
		case .foreign, .accessory, .input: ForeignView(view: model.foreign!)
		#endif
		case .view where model.modal != nil:
			#if os(watchOS)
			ModalView(model: model, modal: model.modal!)
			#else
			ModalView(model: model)
			#endif
		case .view:
			if model.whole { Plane(model: model) } else { Color.clear }
		}
	}

	// On a watch a stretch with a tag is a link, so that the system finds the tap in the text.
	private var words: some View {
		if model.runs.isEmpty { return AnyView(Text(verbatim: directed(model.text))) }
		var all = AttributedString()
		for run in model.runs {
			var part = AttributedString(directed(run.text, first: all.characters.isEmpty))
			part.swiftUI.font = Font(run.font)
			part.swiftUI.foregroundColor = run.color ?? model.color
			if run.underlined { part.swiftUI.underlineStyle = .single }
			if run.struck { part.swiftUI.strikethroughStyle = .single }
			#if os(watchOS)
			if run.tag != 0 { part.link = URL(string: "neon-span:\(run.tag)") }
			#endif
			all += part
		}
		#if os(watchOS)
		return AnyView(Text(all).environment(\.openURL, OpenURLAction { link in
			guard link.scheme == "neon-span", let tag = Int32(link.absoluteString.dropFirst("neon-span:".count)) else { return .systemAction }
			model.press(tag)
			return .handled
		}))
		#else
		return AnyView(Text(all))
		#endif
	}

	// SwiftUI takes a paragraph's direction from its first letter alone, so an unseen mark goes before it.
	private func directed(_ text: String, first: Bool = true) -> String {
		if model.direction == .natural { return text }
		let mark = model.direction == .rightToLeft ? "\u{200F}" : "\u{200E}"
		return (first ? mark : "") + text.replacingOccurrences(of: "\n", with: "\n" + mark)
	}

	@ViewBuilder private func resized(_ image: Image) -> some View {
		switch model.resizes {
		case "contain": image.resizable().scaledToFit()
		case "stretch": image.resizable()
		case "repeat": image.resizable(resizingMode: .tile)
		case "center": image
		default: image.resizable().scaledToFill()
		}
	}
}

// Words aligned to the middle or the far side: as wide as their node, for a screen reader too.
struct Aside<Words: View>: View {
	let align: TextAlignment
	@ViewBuilder let words: Words
	var body: some View {
		words
			.fixedSize(horizontal: false, vertical: true)
			.frame(maxWidth: .infinity, alignment: Alignment(horizontal: align.edge, vertical: .top))
			.contentShape(.accessibility, Rectangle())
	}
}

struct SvgView: View {
	let model: Model
	var body: some View {
		let _ = model.drawn, list = model.displayList
		Canvas { context, size in if !list.isEmpty { context.withCurrent { neonDrawSvg($0, size, list) } } }
	}
}

extension GraphicsContext {
	// The context as UIKit's or AppKit's current one, which their text drawing goes to.
	func withCurrent(_ draw: (CGContext) -> Void) {
		withCGContext { context in
			#if os(macOS)
			let last = NSGraphicsContext.current
			NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
			draw(context)
			NSGraphicsContext.current = last
			#else
			UIGraphicsPushContext(context)
			draw(context)
			UIGraphicsPopContext()
			#endif
		}
	}
}

// The nodes a list is made of, drawn with no choice or modifier they do not use: each costs SwiftUI at every row it makes.
enum Plain { case box, row, words, asideWords }
extension Model {
	var plain: Plain? {
		if isSpecial || speaks || isTurned && !slides || !gradients.isEmpty { return nil }
		if kind == .text { return background == nil && runs.isEmpty && direction == .natural && aligned != "justify" && ellipsis != "clip" ? align == .leading ? .words : .asideWords : nil }
		return kind != .view ? nil : row ? .row : .box
	}
	var truncation: Text.TruncationMode { ellipsis == "head" ? .head : ellipsis == "middle" ? .middle : .tail }
}

extension TextAlignment {
	var edge: HorizontalAlignment { self == .center ? .center : self == .trailing ? .trailing : .leading }
}

#if os(watchOS)
struct PressStyle: ButtonStyle {
	let changed: (Bool) -> Void
	func makeBody(configuration: Configuration) -> some View {
		configuration.label.onChange(of: configuration.isPressed) { _, down in changed(down) }
	}
}
#endif
