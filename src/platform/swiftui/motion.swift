import SwiftUI

// src/platform/native/layerMotion.h: opacity (0) and the transform (1: scale x and y, shift x and y, degrees).
@_cdecl("niLayerWrite") func niLayerWrite(_ view: UnsafeMutableRawPointer, _ property: Int32, _ values: UnsafePointer<Double>, _ count: Int64) {
	let m = model(view)
	if property == 0 { return m.place(\.opacity, values[0]) }
	m.place(\.scale, CGSize(width: values[0], height: values[1]))
	m.place(\.shift, CGSize(width: values[2], height: values[3]))
	m.place(\.degrees, values[4])
}
@_cdecl("niLayerAnimate") func niLayerAnimate(_ view: UnsafeMutableRawPointer, _ property: Int32, _ keyTimes: UnsafePointer<Double>, _ keyCount: Int64, _ values: UnsafePointer<Double>, _ valueCount: Int64, _ durationMs: Double, _ repeatCount: Double, _ autoreverses: Int32, _ startMs: Double, _ offsetMs: Double, _ speed: Double, _ lagMs: Double) { unwritten("layer motion") }
@_cdecl("niLayerRemove") func niLayerRemove(_ view: UnsafeMutableRawPointer, _ property: Int32) {}
@_cdecl("niLayerHold") func niLayerHold(_ timeMs: Double) {}
@_cdecl("niLayerPresented") func niLayerPresented(_ view: UnsafeMutableRawPointer, _ component: Int32) -> Double {
	let m = model(view)
	return [m.opacity, m.scale.width, m.scale.height, m.shift.width, m.shift.height, m.degrees][Int(component)]
}
