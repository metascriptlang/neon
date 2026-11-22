#ifndef NEON_NATIVE_LAYER_MOTION_H
#define NEON_NATIVE_LAYER_MOTION_H

#include <stdint.h>

// A view's compositor layer, for a bridge whose platform runs animations off the app thread
// (src/platform/native/layerMotion.ms). Property 0 is opacity, one value per key; property 1 is
// the transform, five values per key: scaleX, scaleY, translateX, translateY, rotation in degrees,
// applied as the centred matrix niSetTransform applies. Component 0 is opacity, 1 to 5 those five.

// Sets the model value with no implicit animation.
void   niLayerWrite(void *view, int32_t property, const double *values, int64_t count);
// Adds the property's one animation, replacing an earlier one: keyTimes in [0, 1] of durationMs,
// linear between keys, held before its start. Its active local time is offsetMs startMs after a
// stamp lagMs before the call and advances at speed; it is removed when its remaining
// durationMs * repeatCount - offsetMs has played and leaves the model as it is.
void   niLayerAnimate(void *view, int32_t property, const double *keyTimes, int64_t keyCount,
	const double *values, int64_t valueCount, double durationMs, double repeatCount,
	int32_t autoreverses, double startMs, double offsetMs, double speed, double lagMs);
void   niLayerRemove(void *view, int32_t property);
// What the compositor shows now: the model while no animation runs.
double niLayerPresented(void *view, int32_t component);
// Puts the app's clock under the caller: from here every animation added is held, and each one added
// before is held, at its local time at timeMs on the clock niLayerAnimate's startMs and lagMs count
// from. NaN ends it at once (the extern passes NaN for null: the clock is the wall again), so the next
// niLayerAnimate is live. Only a bridge whose compositor has a clock to set (Core Animation) defines it.
void   niLayerHold(double timeMs);

// Core Animation keeps an animation active for duration * repeatCount after beginTime whatever its timeOffset,
// so a timeOffset wraps local time instead of shortening the run (CAMediaTiming.h: t = (tp - begin) * speed +
// offset): the playhead goes into beginTime and timeOffset stays 0.
static inline double niLayerBeginTime(double layerNow, double startMs, double offsetMs, double speed, double lagMs) {
	const double beginZeroMeansCommitTime = 0, justBeforeZero = -1e-9;
	double begin = layerNow + (startMs - lagMs - offsetMs / speed) / 1000.0;
	return begin != beginZeroMeansCommitTime ? begin : justBeforeZero;
}

// An animation held at motion-clock time heldMs, given the motion-clock beginS niLayerBeginTime made for it:
// its local active time, kept inside the active duration the way Exact holds a managed animation
// (SvgScene.swift:183-196), so the held animation is neither before its start nor past its end.
static inline double niLayerHeldOffset(double heldMs, double beginS, double speed, double durationS, double repeatCount, int autoreverses) {
	double active = (heldMs / 1000.0 - beginS) * speed;
	double total = durationS * (repeatCount > 0 ? repeatCount : 1) * (autoreverses ? 2 : 1);
	double last = total - 1e-6;
	return active < 0 ? 0 : active > last ? last : active;
}

#endif
