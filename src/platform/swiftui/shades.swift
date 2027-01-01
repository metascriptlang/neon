import SwiftUI

// One gradient of a node's backgroundImage, placed in its box (src/render/gradient.ms gradientPaints).
struct Shade: Equatable {
	let linear: Bool
	// Linear: where its line starts and ends. Radial: its centre, and its radii.
	let from: CGPoint, to: CGPoint
	let stops: [Gradient.Stop]
}

func shades(_ paints: String) -> [Shade] {
	var words = paints.split(separator: " ")[...], all: [Shade] = []
	func number() -> Double { Double(words.removeFirst())! }
	while let kind = words.popFirst() {
		let space = (0..<6).map { _ in number() }, line = (0..<(kind == "l" ? 4 : 5)).map { _ in number() }
		let stops = (0..<Int(number())).map { _ in
			let place = number(), red = number() / 255, green = number() / 255, blue = number() / 255
			return Gradient.Stop(color: Color(.sRGB, red: red, green: green, blue: blue, opacity: number()), location: place)
		}
		let isLinear = kind == "l"
		all.append(Shade(linear: isLinear, from: isLinear ? CGPoint(x: line[0], y: line[1]) : CGPoint(x: space[4], y: space[5]), to: isLinear ? CGPoint(x: line[2], y: line[3]) : CGPoint(x: space[0], y: space[3]), stops: stops))
	}
	return all
}

struct ShadesView: View {
	let model: Model, size: CGSize

	var body: some View {
		let _ = model.drawn
		ZStack(alignment: .topLeading) {
			model.background ?? .clear
			ForEach(model.gradients.indices, id: \.self) { shown(model.gradients[$0]) }
		}
			.frame(width: size.width, height: size.height, alignment: .topLeading)
	}

	@ViewBuilder private func shown(_ shade: Shade) -> some View {
		let w = max(size.width, 1), h = max(size.height, 1), stops = Gradient(stops: shade.stops).colorSpace(.device), from = UnitPoint(x: shade.from.x / w, y: shade.from.y / h)
		if shade.linear {
			Rectangle().fill(.linearGradient(stops, startPoint: from, endPoint: UnitPoint(x: shade.to.x / w, y: shade.to.y / h)))
		} else {
			// SwiftUI draws a circle: of the smaller radius, in a box that is then stretched along the other.
			let least = min(shade.to.x, shade.to.y), across = least / shade.to.x, down = least / shade.to.y
			Rectangle().fill(.radialGradient(stops, center: from, startRadius: 0, endRadius: least))
				.frame(width: w * across, height: h * down)
				.scaleEffect(x: 1 / across, y: 1 / down, anchor: .topLeading)
				.frame(width: w, height: h, alignment: .topLeading)
		}
	}
}
