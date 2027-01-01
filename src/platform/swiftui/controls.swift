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
			#if os(watchOS)
			.standing(model)
			.opacity(modal.arrives == "fade" && !arrived && !modal.arrived ? 0 : 1)
			.offset(y: modal.arrives == "slide" && !arrived && !modal.arrived ? model.frame.height : 0)
			.onAppear { withAnimation(.easeInOut(duration: 0.3)) { arrived = true } completion: { modal.arrived = true } }
			#endif
	}
}

extension View {
	// All a screen reader is told of while it stands. Said where the app's other nodes are drawn, or they would not know.
	func standing(_ modal: Model) -> some View {
		accessibilityElement(children: .contain)
			.accessibilityAddTraits(.isModal)
			.accessibilityAction(.escape) { modal.tell(.close, "") }
	}
}

#if os(iOS)
// UIKit's own, which SwiftUI's Toggle is too: SwiftUI has no colour for the thumb.
struct SwitchView: UIViewRepresentable {
	let model: Model
	let widget: Widget
	let drawn: Int

	func makeUIView(context: Context) -> UISwitch {
		let view = UISwitch()
		view.addAction(UIAction { [weak view] _ in
			guard let view else { return }
			model.tell(.value, view.isOn ? "true" : "false")
			// The program holds the value: a flip it does not take goes back.
			if view.isOn != widget.on { view.setOn(widget.on, animated: true) }
		}, for: .valueChanged)
		return view
	}
	func updateUIView(_ view: UISwitch, context: Context) {
		if view.isOn != widget.on { view.setOn(widget.on, animated: true) }
		view.thumbTintColor = widget.thumb.map(UIColor.init)
		view.onTintColor = widget.tint.map(UIColor.init)
		view.backgroundColor = widget.offTint.map(UIColor.init)
		view.layer.cornerRadius = switchSize.height / 2
	}
}
#else
struct SwitchView: View {
	let model: Model
	let widget: Widget
	let drawn: Int

	var body: some View {
		Toggle(isOn: Binding(get: { widget.flipped ?? widget.on }, set: flip)) { EmptyView() }
			.labelsHidden()
			.toggleStyle(.switch)
			.tint(widget.tint)
			.background { if let color = widget.offTint { Capsule().fill(color) } }
	}

	// The program holds the value: a flip it does not take goes back.
	private func flip(_ on: Bool) {
		widget.flipped = on
		model.redraw()
		model.tell(.value, on ? "true" : "false")
		DispatchQueue.main.async {
			widget.flipped = nil
			model.redraw()
		}
	}
}
#endif

#if os(watchOS)
struct SpinnerView: View {
	let widget: Widget
	let drawn: Int
	var body: some View { if widget.spins { ProgressView().tint(widget.tint ?? .gray) } else { Color.clear } }
}
#elseif os(iOS)
struct SpinnerView: UIViewRepresentable {
	let widget: Widget
	let drawn: Int
	func makeUIView(context: Context) -> UIActivityIndicatorView {
		let view = UIActivityIndicatorView(style: .medium)
		view.accessibilityTraits = .updatesFrequently // which it loses to SwiftUI's own
		return view
	}
	func updateUIView(_ view: UIActivityIndicatorView, context: Context) {
		view.color = widget.tint.map(UIColor.init) ?? .gray
		view.hidesWhenStopped = !widget.staysWhenStopped
		if widget.spins { view.startAnimating() } else { view.stopAnimating() }
	}
	func sizeThatFits(_ size: ProposedViewSize, uiView: UIActivityIndicatorView, context: Context) -> CGSize? { size.replacingUnspecifiedDimensions() }
}
#endif
