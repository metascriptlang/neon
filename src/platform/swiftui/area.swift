#if os(watchOS)
import SwiftUI

// A <Void> on a watch, whose SDK has no view or layer to give Void: it draws into memory, and each frame comes here as a
// picture (void/src/platform/watchos/metalScreen.h).
final class Area {
	let heard: NeonAreaEvent
	var picture: CGImage?
	var size = CGSize.zero
	var down = false
	init(_ heard: @escaping NeonAreaEvent) { self.heard = heard }
}

@_cdecl("neonAreaCreate") func neonAreaCreate(_ heard: @escaping NeonAreaEvent) -> UnsafeMutableRawPointer {
	let m = Model(.foreign)
	m.area = Area(heard)
	return Unmanaged.passRetained(m).toOpaque()
}
@_cdecl("neonAreaShow") func neonAreaShow(_ node: UnsafeMutableRawPointer, _ picture: CGImage) {
	model(node).area!.picture = picture
	model(node).redraw()
}

struct AreaView: View {
	let model: Model, area: Area
	@Environment(\.displayScale) private var pixels
	@GestureState private var touching = false

	var body: some View {
		held
			.onChange(of: model.frame.size, initial: true) { resize() }
			// A drag the system took away ends with no onEnded.
			.onChange(of: touching) { if !touching { DispatchQueue.main.async { if area.down { touch(4, .zero) } } } }
	}

	// A drag keeps the ScrollView around it still, so in one the finger rests first, and a finger that moves at once scrolls.
	@ViewBuilder private var held: some View {
		let whole = shown.frame(width: model.frame.width, height: model.frame.height).contentShape(Rectangle())
		if model.isScrolled {
			whole.gesture(LongPressGesture(minimumDuration: 0.15).sequenced(before: finger).exclusively(before: SpatialTapGesture().onEnded {
				touch(1, $0.location)
				touch(3, $0.location)
			}))
		} else {
			whole.gesture(finger)
		}
	}

	private var finger: some Gesture {
		DragGesture(minimumDistance: 0)
			.updating($touching) { _, touching, _ in touching = true }
			.onChanged { touch(area.down ? 2 : 1, $0.location) }
			.onEnded { touch(3, $0.location) }
	}

	@ViewBuilder private var shown: some View {
		if let picture = area.picture { Image(decorative: picture, scale: 1).resizable() } else { Color.clear }
	}

	private func resize() {
		let size = CGSize(width: (model.frame.width * pixels).rounded(), height: (model.frame.height * pixels).rounded())
		if size == area.size || size.width <= 0 || size.height <= 0 { return }
		area.size = size
		tell(0, CGPoint(x: size.width, y: size.height))
	}

	private func touch(_ phase: Int32, _ at: CGPoint) {
		area.down = phase < 3
		tell(phase, CGPoint(x: at.x * pixels, y: at.y * pixels))
	}

	private func tell(_ event: Int32, _ at: CGPoint) {
		area.heard(Unmanaged.passUnretained(model).toOpaque(), event, Float(at.x), Float(at.y), Float(pixels))
	}
}

private extension Model {
	var isScrolled: Bool {
		var at = parent
		while let m = at { if m.kind == .scroll { return true }; at = m.parent }
		return false
	}
}
#endif
