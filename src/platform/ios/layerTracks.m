#include <TargetConditionals.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "component.h"
#import "layerTracks.h"
#include <math.h>

@implementation NeonHeldLayerTrack
@end

static char kNeonLayerTracksKey;

BOOL neonLayerTrackHeld(NeonHeldLayerTrack *track) { return !isnan(track.heldOffset); }

CAKeyframeAnimation *neonHeldLayerAnimation(NeonHeldLayerTrack *track) {
	if (!neonLayerTrackHeld(track)) return track.animation;
	CAKeyframeAnimation *held = [track.animation copy];
	held.speed = 0;
	held.timeOffset = track.heldOffset;
	held.beginTime = 0;
	return held;
}

NSMutableDictionary<NSString *, NeonHeldLayerTrack *> *neonLayerTracksOf(UIView *v, BOOL create) {
	NSMutableDictionary *tracks = objc_getAssociatedObject(v, &kNeonLayerTracksKey);
	if (!tracks && create) {
		tracks = [NSMutableDictionary dictionary];
		objc_setAssociatedObject(v, &kNeonLayerTracksKey, tracks, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	}
	return tracks;
}

CFTimeInterval neonLayerTrackEnd(CAKeyframeAnimation *animation) {
	float repeats = animation.repeatCount > 0 ? animation.repeatCount : 1;
	double active = animation.duration * repeats * (animation.autoreverses ? 2 : 1);
	return animation.beginTime + active / animation.speed;
}

// UIKit drops a layer's animations when its view leaves the window (observed on the simulator, 2026-12-02); re-add them
// on return from the record niLayerAnimate keeps, as macOS does (macos/bridge.m rehandLayerTracks) and as Exact
// re-applies a view's retained animation specs when it reappears (SvgScene.swift:674-678).
void neonRehandLayerTracks(UIView *v) {
	NSMutableDictionary<NSString *, NeonHeldLayerTrack *> *tracks = neonLayerTracksOf(v, NO);
	if (!tracks.count || !v.window) return;
	CALayer *layer = v.layer;
	CFTimeInterval now = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
	for (NSString *key in tracks.allKeys) {
		NeonHeldLayerTrack *track = tracks[key];
		if (!neonLayerTrackHeld(track) && now >= neonLayerTrackEnd(track.animation)) {
			[tracks removeObjectForKey:key];
			continue;
		}
		if (![layer animationForKey:key]) [layer addAnimation:neonHeldLayerAnimation(track) forKey:key];
	}
}
#endif
