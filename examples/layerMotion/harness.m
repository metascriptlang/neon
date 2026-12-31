#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <time.h>
#include <unistd.h>
#include "harness.h"
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
typedef UIView PlatformView;
#else
#import <AppKit/AppKit.h>
typedef NSView PlatformView;
#endif

#ifdef NEON_SWIFTUI
void *neonMover(void *view);
static PlatformView *viewOf(void *view) { return (__bridge PlatformView *)neonMover(view); }
static CALayer *layerOf(void *view) { return viewOf(view).subviews.firstObject.layer; }
#else
static PlatformView *viewOf(void *view) { return (__bridge PlatformView *)view; }
static CALayer *layerOf(void *view) { return viewOf(view).layer; }
#endif

static double g_opacity[2], g_x[2], g_atMs[2];
static atomic_int g_ready;

static void sample(CALayer *layer, int index) {
	[CATransaction begin];
	g_opacity[index] = layer.presentationLayer.opacity;
	g_x[index] = layer.presentationLayer.transform.m41;
	g_atMs[index] = CACurrentMediaTime() * 1000.0;
	[CATransaction commit];
}

static void sampleLayerLater(CALayer *layer, double firstMs, double secondMs) {
	atomic_store(&g_ready, 0);
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
		usleep((useconds_t)(firstMs * 1000.0));
		sample(layer, 0);
		usleep((useconds_t)((secondMs - firstMs) * 1000.0));
		sample(layer, 1);
		atomic_store(&g_ready, 1);
	});
}

void motionSampleLater(void *view, double firstMs, double secondMs) {
	sampleLayerLater(layerOf(view), firstMs, secondMs);
}

void motionSampleNow(void *view) { sample(layerOf(view), 0); }

double motionMediaMs(void) { return CACurrentMediaTime() * 1000.0; }

double motionMainMs(void) { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) / 1e6; }

static CALayer *g_wallLayer;

// A sublayer with its own plain CABasicAnimation: motion no Neon track owns, which keeps running on the wall.
void motionAddWallAnimation(void *view, double durationMs) {
	CALayer *host = layerOf(view);
	[g_wallLayer removeFromSuperlayer];
	g_wallLayer = [CALayer layer];
	g_wallLayer.frame = CGRectMake(0, 0, 10, 10);
	CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
	fade.fromValue = @0;
	fade.toValue = @1;
	fade.duration = durationMs / 1000.0;
	fade.removedOnCompletion = NO;
	fade.fillMode = kCAFillModeForwards;
	[g_wallLayer addAnimation:fade forKey:@"wall"];
	[host addSublayer:g_wallLayer];
	[CATransaction flush];
}

void motionSampleWallLater(double firstMs, double secondMs) { sampleLayerLater(g_wallLayer, firstMs, secondMs); }

int32_t motionSamplesReady(void) { return atomic_load(&g_ready); }
double motionSampledOpacity(int32_t index) { return g_opacity[index & 1]; }
double motionSampledX(int32_t index) { return g_x[index & 1]; }
double motionSampledAtMs(int32_t index) { return g_atMs[index & 1]; }

void motionCommit(void) { [CATransaction flush]; }

static PlatformView *g_detachedParent;

void motionDetach(void *view) {
	PlatformView *v = viewOf(view);
	g_detachedParent = v.superview;
	[v removeFromSuperview];
	[CATransaction flush];
}

void motionReattach(void *view) {
	[g_detachedParent addSubview:viewOf(view)];
	g_detachedParent = nil;
	[CATransaction flush];
}

double motionCentreFromTop(void *view) {
	CALayer *layer = layerOf(view);
#if TARGET_OS_IPHONE
	CALayer *window = viewOf(view).window.layer;
#else
	CALayer *window = viewOf(view).window.contentView.layer;
#endif
	const double y = [layer convertPoint:CGPointMake(CGRectGetMidX(layer.bounds), CGRectGetMidY(layer.bounds)) toLayer:window].y;
	return window.contentsAreFlipped || TARGET_OS_IPHONE ? y : window.bounds.size.height - y;
}

int32_t motionHasAnimation(void *view, int32_t property) {
	CALayer *layer = layerOf(view);
	return [layer animationForKey:property == 0 ? @"neon.opacity" : @"neon.transform"] != nil;
}
