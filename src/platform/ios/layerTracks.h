#ifndef NEON_IOS_LAYER_TRACKS_H
#define NEON_IOS_LAYER_TRACKS_H

#import <UIKit/UIKit.h>

// The record of the layer tracks the bridge hands a view (niLayerAnimate), shared with every component view's
// didMoveToWindow through neonRehandLayerTracks (component.h), so a component compiles without the host's bridge.
// Under niLayerHold an animation is installed as a copy held at its local time, as Exact holds a managed
// animation (SvgScene.swift:81-99): speed 0, timeOffset the local time, beginTime 0. The record keeps the live one.
@interface NeonHeldLayerTrack : NSObject
@property(nonatomic, strong) CAKeyframeAnimation *animation;
@property(nonatomic, weak) CALayer *layer;
@property(nonatomic, copy) NSString *key;
@property(nonatomic) double motionBegin, heldOffset;
@end

BOOL neonLayerTrackHeld(NeonHeldLayerTrack *track);
CAKeyframeAnimation *neonHeldLayerAnimation(NeonHeldLayerTrack *track);
NSMutableDictionary<NSString *, NeonHeldLayerTrack *> *neonLayerTracksOf(UIView *v, BOOL create);
CFTimeInterval neonLayerTrackEnd(CAKeyframeAnimation *animation);

#endif
