#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import "../macos/view.h"
#elif TARGET_OS_WATCH
#include "../swiftui/glue.h"
#include "../../../../void/src/platform/watchos/metalScreen.h"
#else
#import "../ios/component.h"
#endif
#import <QuartzCore/CAMetalLayer.h>
#include "../native/app.h"
#include "../native/voidArea.h"

enum { MAX_AREA_TOUCHES = 32 };

static msClosure s_handler;
static void *g_view;
static int g_event, g_width, g_height;
static float g_scale;
static int g_touchCount;
static long long g_touchIds[MAX_AREA_TOUCHES];
static float g_touchX[MAX_AREA_TOUCHES], g_touchY[MAX_AREA_TOUCHES];
static int g_touchChanged[MAX_AREA_TOUCHES];

#if TARGET_OS_OSX
static double g_pointer[NI_AREA_POINTER_FIELDS];
static BOOL g_wheelTaken;

@interface NeonVoidAreaView : NeonView <NeonComponentView>
@property (nonatomic) NSSize neonPixels;
@property (nonatomic) CGFloat neonScale;
@property (nonatomic) NSPoint neonLast;
@end

@implementation NeonVoidAreaView

- (void)setProp:(const char *)name value:(const char *)value { (void)name; (void)value; }
- (NSView *)neonNativeTarget { return self; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (NSView *)hitTest:(NSPoint)point { return NSPointInRect([self convertPoint:point fromView:self.superview], self.bounds) ? self : nil; }

- (instancetype)initWithFrame:(NSRect)frame {
	self = [super initWithFrame:frame];
	if (self) [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
		options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil]];
	return self;
}

- (void)neonEmit:(int)event {
	g_view = (__bridge void *)self;
	g_event = event;
	niInvokeClosure(s_handler);
}

// Void draws only into a window that shows, so the area is told again when it comes into one.
- (void)neonMeasure:(BOOL)again {
	if (!self.window) return;
	CGFloat scale = self.window.backingScaleFactor;
	NSSize pixels = NSMakeSize(round(self.bounds.size.width * scale), round(self.bounds.size.height * scale));
	if (pixels.width <= 0 || pixels.height <= 0) return;
	if (!again && NSEqualSizes(pixels, self.neonPixels) && scale == self.neonScale) return;
	self.neonPixels = pixels;
	self.neonScale = scale;
	g_width = (int)pixels.width;
	g_height = (int)pixels.height;
	g_scale = (float)scale;
	[self neonEmit:0];
}
- (void)setFrameSize:(NSSize)size {
	[super setFrameSize:size];
	[self neonMeasure:NO];
}
- (void)viewDidChangeBackingProperties {
	[super viewDidChangeBackingProperties];
	[self neonMeasure:NO];
}
- (void)viewDidMoveToWindow {
	[super viewDidMoveToWindow];
	[self neonMeasure:YES];
}

// The records of Ion's window (ion/src/platform/macos/core/contentHost.m handlePointer), in the area's own pixels.
- (void)neonPointer:(NSEvent *)event kind:(int)kind {
	NSPoint at = [self convertPoint:event.locationInWindow fromView:nil];
	at = NSMakePoint(at.x * self.neonScale, at.y * self.neonScale);
	const BOOL wheel = kind == NI_AREA_WHEEL, precise = wheel && event.hasPreciseScrollingDeltas;
	const double unit = precise ? self.neonScale : 1;
	const NSEventModifierFlags held = event.modifierFlags;
	g_pointer[NI_AREA_KIND] = kind;
	g_pointer[NI_AREA_X] = at.x;
	g_pointer[NI_AREA_Y] = at.y;
	g_pointer[NI_AREA_DX] = wheel ? -event.scrollingDeltaX * unit : at.x - self.neonLast.x;
	g_pointer[NI_AREA_DY] = wheel ? event.scrollingDeltaY * unit : at.y - self.neonLast.y;
	g_pointer[NI_AREA_LINES] = wheel && !precise;
	g_pointer[NI_AREA_BUTTON] = kind == NI_AREA_DOWN || kind == NI_AREA_UP ? event.buttonNumber + 1 : 0;
	g_pointer[NI_AREA_MODS] = ((held & NSEventModifierFlagShift) ? 1 : 0) | ((held & NSEventModifierFlagControl) ? 2 : 0) |
		((held & NSEventModifierFlagOption) ? 4 : 0) | ((held & NSEventModifierFlagCommand) ? 8 : 0);
	self.neonLast = at;
	[self neonEmit:5];
}
- (void)mouseDown:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_DOWN]; }
- (void)mouseUp:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_UP]; }
- (void)mouseDragged:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_MOTION]; }
- (void)rightMouseDown:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_DOWN]; }
- (void)rightMouseUp:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_UP]; }
- (void)rightMouseDragged:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_MOTION]; }
- (void)otherMouseDown:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_DOWN]; }
- (void)otherMouseUp:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_UP]; }
- (void)otherMouseDragged:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_MOTION]; }
- (void)mouseMoved:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_MOTION]; }
- (void)mouseExited:(NSEvent *)event { [self neonPointer:event kind:NI_AREA_LEAVE]; }
// A wheel nothing in the area takes goes on to the ScrollView the area lies in.
- (void)scrollWheel:(NSEvent *)event {
	g_wheelTaken = NO;
	[self neonPointer:event kind:NI_AREA_WHEEL];
	if (!g_wheelTaken) [super scrollWheel:event];
}

@end

double niLastVoidAreaPointer(int field) { return g_pointer[field]; }
void niVoidAreaTookWheel(int taken) { g_wheelTaken = taken != 0; }
// Void's macOS driver puts a layer of its own on the view it is given (void/src/host/bridgeEmbed.m).
long long niVoidAreaLayer(void *view) { return (long long)(uintptr_t)view; }
#elif TARGET_OS_WATCH
static void heard(void *node, int32_t event, float x, float y, float scale) {
	g_view = node;
	g_event = event;
	if (event == 0) {
		g_width = (int)x;
		g_height = (int)y;
		g_scale = scale;
	} else {
		g_touchCount = 1;
		g_touchIds[0] = 1;
		g_touchX[0] = x;
		g_touchY[0] = y;
		g_touchChanged[0] = 1;
	}
	niInvokeClosure(s_handler);
}
void *niVoidAreaCreate(void) { return neonAreaCreate(heard); }
// Void copies it when it makes the view.
long long niVoidAreaLayer(void *view) {
	static VoidWatchView screen;
	screen = (VoidWatchView){ neonAreaShow, view };
	return (long long)(uintptr_t)&screen;
}
#else
@interface NeonVoidAreaView : UIView <NeonComponentView>
@property (nonatomic) int neonWidth;
@property (nonatomic) int neonHeight;
@property (nonatomic) CGFloat neonScale;
@end

@implementation NeonVoidAreaView

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.multipleTouchEnabled = YES;
	}
	return self;
}

- (void)neonSetProp:(const char *)name value:(const char *)value {}

- (void)neonEmit:(int)event {
	g_view = (__bridge void *)self;
	g_event = event;
	niInvokeClosure(s_handler);
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat scale = self.window ? self.window.screen.scale : UIScreen.mainScreen.scale;
	self.layer.contentsScale = scale;
	int width = (int)lround(self.bounds.size.width * scale);
	int height = (int)lround(self.bounds.size.height * scale);
	if (width <= 0 || height <= 0) return;
	if (width == self.neonWidth && height == self.neonHeight && scale == self.neonScale) return;
	self.neonWidth = width;
	self.neonHeight = height;
	self.neonScale = scale;
	g_width = width;
	g_height = height;
	g_scale = (float)scale;
	[self neonEmit:0];
}

- (void)neonTouches:(NSSet<UITouch *> *)changed event:(UIEvent *)event phase:(int)phase {
	CGFloat scale = self.neonScale > 0 ? self.neonScale : self.contentScaleFactor;
	g_touchCount = 0;
	for (UITouch *touch in [event touchesForView:self]) {
		if (g_touchCount == MAX_AREA_TOUCHES) break;
		CGPoint at = [touch locationInView:self];
		g_touchIds[g_touchCount] = (long long)(uintptr_t)(__bridge void *)touch;
		g_touchX[g_touchCount] = (float)(at.x * scale);
		g_touchY[g_touchCount] = (float)(at.y * scale);
		g_touchChanged[g_touchCount] = [changed containsObject:touch] ? 1 : 0;
		g_touchCount++;
	}
	[self neonEmit:phase];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self neonTouches:touches event:event phase:1]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self neonTouches:touches event:event phase:2]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self neonTouches:touches event:event phase:3]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self neonTouches:touches event:event phase:4]; }

@end

long long niVoidAreaLayer(void *view) { return (long long)(uintptr_t)(__bridge void *)((__bridge UIView *)view).layer; }
#endif

#if !TARGET_OS_WATCH
void *niVoidAreaCreate(void) { return CFBridgingRetain([[NeonVoidAreaView alloc] initWithFrame:CGRectZero]); }
#endif
void niSetVoidAreaHandler(msClosure handler) { s_handler = handler; }
void *niLastVoidAreaView(void) { return g_view; }
int niLastVoidAreaEvent(void) { return g_event; }
int niLastVoidAreaWidth(void) { return g_width; }
int niLastVoidAreaHeight(void) { return g_height; }
float niLastVoidAreaScale(void) { return g_scale; }
int niLastVoidAreaTouchCount(void) { return g_touchCount; }
long long niLastVoidAreaTouchId(int index) { return g_touchIds[index]; }
float niLastVoidAreaTouchX(int index) { return g_touchX[index]; }
float niLastVoidAreaTouchY(int index) { return g_touchY[index]; }
int niLastVoidAreaTouchChanged(int index) { return g_touchChanged[index]; }
