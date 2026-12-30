#import <Foundation/Foundation.h>
#include "runtime/promise/dispatch.h"
#include "../native/bridge.h"
#include "../native/app.h"
#include "../native/loop.h"
#include "glue.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static msClosure s_mount, s_touch, s_resize, s_scroll, s_teardown, s_loop, s_frame, s_control, s_environment, s_app;
static void *s_container;
static float s_width, s_height;
static CFRunLoopTimerRef s_timer;
static float s_covered[4], s_keyboard;
static double s_frameTime;
static int s_dark = 1;

static struct { int32_t tag, phase; float x, y; double time; } s_touched;
static struct { int32_t tag, phase; float x, y, w, h, contentW, contentH; } s_scrolled;
static struct { int32_t tag, phase; char *value; float w, h; } s_controlled;

static void invoke(msClosure c) {
	if (c.env) ((void (*)(void *))c.fn)(c.env);
	else ((void (*)(void))c.fn)();
}

static void pump(CFRunLoopTimerRef timer, void *info) {
	(void)timer;
	(void)info;
	if (s_loop.fn) invoke(s_loop);
	else niLoopRun();
	neonSettle();
	const int ms = niLoopNext();
	CFRunLoopTimerSetNextFireDate(s_timer, ms < 0 ? NSDate.distantFuture.timeIntervalSinceReferenceDate : CFAbsoluteTimeGetCurrent() + ms / 1000.0);
}

static void selectorReady(CFFileDescriptorRef selector, CFOptionFlags flags, void *info) {
	(void)flags;
	(void)info;
	pump(NULL, NULL);
	CFFileDescriptorEnableCallBacks(selector, kCFFileDescriptorReadCallBack);
}

static void loopStart(void) {
	(void)msGetDispatcher();
	const CFTimeInterval never = NSDate.distantFuture.timeIntervalSinceReferenceDate;
	s_timer = CFRunLoopTimerCreate(kCFAllocatorDefault, never, never, 0, 0, pump, NULL);
	CFRunLoopAddTimer(CFRunLoopGetMain(), s_timer, kCFRunLoopCommonModes);
	const int fd = msGetDispatcherSelectorFd();
	if (fd < 0) {
		fprintf(stderr, "neon swiftui host: the dispatcher has no selector fd to wake the loop on\n");
		abort();
	}
	CFFileDescriptorRef selector = CFFileDescriptorCreate(kCFAllocatorDefault, fd, false, selectorReady, NULL);
	CFFileDescriptorEnableCallBacks(selector, kCFFileDescriptorReadCallBack);
	CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(kCFAllocatorDefault, selector, 0);
	CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
	CFRelease(source);
}

static void call(msClosure c) {
	if (!c.fn) return;
	invoke(c);
	neonSettle();
	if (s_timer) CFRunLoopTimerSetNextFireDate(s_timer, CFAbsoluteTimeGetCurrent());
}

void neonMount(void *container, float width, float height) {
	s_container = container;
	s_width = width;
	s_height = height;
	call(s_mount);
}

void neonResize(float width, float height) {
	if (width == s_width && height == s_height) return;
	s_width = width;
	s_height = height;
	call(s_resize);
}

void neonSafeArea(float top, float right, float bottom, float left) {
	const float edges[4] = { top, right, bottom, left };
	if (memcmp(edges, s_covered, sizeof edges) == 0) return;
	memcpy(s_covered, edges, sizeof edges);
	if (s_container) call(s_resize);
}
float niSafeAreaInset(int edge) { return s_covered[edge]; }

void neonKeyboard(float covered) {
	const float height = covered > s_covered[2] ? covered - s_covered[2] : 0;
	if (height == s_keyboard) return;
	s_keyboard = height;
	call(s_environment);
}
float niKeyboardHeight(void) { return s_keyboard; }

static int s_event;
static char *s_eventValue;
void niAppEmit(int kind, NSString *value) {
	free(s_eventValue);
	s_eventValue = strdup(value.UTF8String ?: "");
	s_event = kind;
	call(s_app);
}
void neonAppEvent(int32_t kind, const char *value) { niAppEmit(kind, @(value)); }
const char *niAppCall(const char *name, const char *arg) {
	static char *reply;
	free(reply);
	return reply = neonAppCall(name, arg ? arg : "");
}
int niLastAppEvent(void) { return s_event; }
const char *niLastAppValue(void) { return s_eventValue ? s_eventValue : ""; }

void neonScheme(int32_t dark) {
	if (dark == s_dark) return;
	s_dark = dark;
	if (s_container) call(s_environment);
}
int niColorScheme(void) { return s_dark; }

extern double msTimeMonotonic(void);
void neonFrame(double untilShownMs) {
	s_frameTime = msTimeMonotonic() + untilShownMs;
	call(s_frame);
}
double niFrameTime(void) { return s_frameTime; }

void neonTouch(int32_t tag, int32_t phase, float x, float y) {
	s_touched.tag = tag;
	s_touched.phase = phase;
	s_touched.x = x;
	s_touched.y = y;
	s_touched.time = NSProcessInfo.processInfo.systemUptime * 1000.0;
	call(s_touch);
}

void neonScrolled(int32_t tag, int32_t phase, float x, float y, float w, float h, float contentW, float contentH) {
	s_scrolled.tag = tag;
	s_scrolled.phase = phase;
	s_scrolled.x = x;
	s_scrolled.y = y;
	s_scrolled.w = w;
	s_scrolled.h = h;
	s_scrolled.contentW = contentW;
	s_scrolled.contentH = contentH;
	call(s_scroll);
}

void neonControl(int32_t tag, int32_t phase, const char *value, float w, float h) {
	free(s_controlled.value);
	s_controlled.tag = tag;
	s_controlled.phase = phase;
	s_controlled.value = strdup(value);
	s_controlled.w = w;
	s_controlled.h = h;
	call(s_control);
}

void niRegisterApp(msClosure mount) { s_mount = mount; }
int niRunApp(void) { loopStart(); return 0; }
void niSetTouchHandler(msClosure handler) { s_touch = handler; }
void niSetResizeHandler(msClosure handler) { s_resize = handler; }
void niSetScrollHandler(msClosure handler) { s_scroll = handler; }
void niSetTeardownHandler(msClosure handler) { s_teardown = handler; }
void niSetLoopHandler(msClosure handler) { s_loop = handler; }
void niSetFrameHandler(msClosure handler) { s_frame = handler; }
void niSetControlHandler(msClosure handler) { s_control = handler; }
void niSetEnvironmentHandler(msClosure handler) { s_environment = handler; }
void niSetAppHandler(msClosure handler) { s_app = handler; }
void niInvokeClosure(msClosure c) { call(c); }

void *niContainerView(void) { return s_container; }
float niScreenWidth(void) { return s_width; }
float niScreenHeight(void) { return s_height; }

int niLastTouchTag(void) { return s_touched.tag; }
int niLastTouchPhase(void) { return s_touched.phase; }
float niLastTouchX(void) { return s_touched.x; }
float niLastTouchY(void) { return s_touched.y; }
double niLastTouchTime(void) { return s_touched.time; }
double niProgramTime(double touchTimeMs) { return msTimeMonotonic() + (touchTimeMs - NSProcessInfo.processInfo.systemUptime * 1000.0); }

int niLastScrollTag(void) { return s_scrolled.tag; }
int niLastScrollPhase(void) { return s_scrolled.phase; }
float niLastScrollX(void) { return s_scrolled.x; }
float niLastScrollY(void) { return s_scrolled.y; }
float niLastScrollWidth(void) { return s_scrolled.w; }
float niLastScrollHeight(void) { return s_scrolled.h; }
float niLastScrollContentWidth(void) { return s_scrolled.contentW; }
float niLastScrollContentHeight(void) { return s_scrolled.contentH; }

int niLastControlTag(void) { return s_controlled.tag; }
int niLastControlPhase(void) { return s_controlled.phase; }
const char *niLastControlValue(void) { return s_controlled.value ? s_controlled.value : ""; }
float niLastControlWidth(void) { return s_controlled.w; }
float niLastControlHeight(void) { return s_controlled.h; }

// Not written yet: each says so once, or answers "nothing".
static void missing(const char *what) { fprintf(stderr, "neon swiftui host: %s is not written yet\n", what); }
void niSetResponder(void *view, int block) { (void)view; (void)block; }
void niClearResponder(void) {}
void niAccessibilityFocus(void *view) { (void)view; missing("accessibility focus"); }
void niSetAppEventResult(int result) { (void)result; }
