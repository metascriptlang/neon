import SwiftUI

// The app's layer above itself, where src/components/modal.ms portals it.
struct ModalView: View {
	let model: Model
	#if os(watchOS)
	let modal: Modal
	@State private var arrived = false
	#endif

	var body: some View {
		Plane(model: model)
			.contentShape(Rectangle())
			.accessibilityElement(children: .contain)
			.accessibilityAddTraits(.isModal)
			.accessibilityAction(.escape) { model.tell(7, "") }
			#if os(watchOS)
			.opacity(modal.arrives == "fade" && !arrived && !modal.arrived ? 0 : 1)
			.offset(y: modal.arrives == "slide" && !arrived && !modal.arrived ? model.frame.height : 0)
			.onAppear { withAnimation(.easeInOut(duration: 0.3)) { arrived = true } completion: { modal.arrived = true } }
			#endif
	}
}

struct SwitchView: View {
	let model: Model
	let widget: Widget

	var body: some View {
		let _ = model.drawn
		Toggle(isOn: Binding(get: { widget.flipped ?? widget.on }, set: flip)) { EmptyView() }
			.labelsHidden()
			.toggleStyle(.switch)
			.tint(widget.tint)
			.background { if let color = widget.offTint { Capsule().fill(color) } }
			.disabled(!widget.enabled)
	}

	// The program holds the value: a flip it does not take goes back.
	private func flip(_ on: Bool) {
		widget.flipped = on
		model.redraw()
		model.tell(4, on ? "true" : "false")
		DispatchQueue.main.async {
			widget.flipped = nil
			model.redraw()
		}
	}
}
