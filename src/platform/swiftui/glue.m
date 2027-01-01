#import <Foundation/Foundation.h>
#include "../native/app.h"
#include "../apple/events.h"
#include "glue.h"
#if TARGET_OS_OSX
#include "../macos/handoff.h"
#include "../native/loop.h"
#else
#include "../apple/runLoop.h"
#endif
#include <stdio.h>

static void *s_container;
static float s_width, s_height;
static float s_covered[4], s_keyboard;
static int s_dark = 1;

#if TARGET_OS_OSX
// Ion's window runs the program's loop, once a frame (src/platform/macos/ion.ms).
static msClosure s_requester;
static BOOL s_asked, s_inFrame, s_wanted;
static void wake(void) {
	if (s_asked || s_inFrame || !s_requester.fn) return;
	s_asked = YES;
	invoke(s_requester);
}
void neonWake(void) { wake(); }
#else
static void loopRan(void) { neonSettle(); }
static void wake(void) { loopArm(0); }
#endif

static void call(msClosure c) {
	if (!c.fn) return;
	invoke(c);
	neonSettle();
	wake();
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

#if !TARGET_OS_IOS // iOS has src/platform/ios/app.m
static msClosure s_app;
static int s_event;
static char *s_eventValue;
void niAppEmit(int kind, NSString *value) {
	free(s_eventValue);
	s_eventValue = strdup(value.UTF8String ?: "");
	s_event = kind;
	call(s_app);
}
void neonAppEvent(int32_t kind, const char *value) { niAppEmit(kind, @(value)); }
void niSetAppHandler(msClosure handler) { s_app = handler; }
void niSetAppEventResult(int result) { (void)result; }
const char *niAppCall(const char *name, const char *arg) {
	static char *reply;
	free(reply);
	return reply = neonAppCall(name, arg ? arg : "");
}
int niLastAppEvent(void) { return s_event; }
const char *niLastAppValue(void) { return s_eventValue ? s_eventValue : ""; }
#endif

void neonScheme(int32_t dark) {
	if (dark == s_dark) return;
	s_dark = dark;
	if (s_container) call(s_environment);
}
int niColorScheme(void) { return s_dark; }

extern double msTimeMonotonic(void);
void neonFrame(double untilShownMs) {
	g_frameTime = msTimeMonotonic() + untilShownMs;
	call(s_frame);
}

void neonTouch(int32_t tag, int32_t phase, float x, float y, double timeMs) {
	g_touchTag = tag;
	g_touchPhase = phase;
	g_touchX = x;
	g_touchY = y;
	g_touchTime = timeMs;
	call(s_touch);
}

void neonScrolled(int32_t tag, int32_t phase, float x, float y, float w, float h, float contentW, float contentH) {
	g_scrollTag = tag;
	g_scrollPhase = phase;
	g_scrollX = x;
	g_scrollY = y;
	g_scrollW = w;
	g_scrollH = h;
	g_scrollContentW = contentW;
	g_scrollContentH = contentH;
	call(s_scroll);
}

void neonControl(int32_t tag, int32_t phase, const char *value, float w, float h) {
#if TARGET_OS_OSX
	neonTellMoves();
#endif
	holdControl(tag, phase, value, w, h);
	call(s_control);
}

#if TARGET_OS_OSX
static void require(BOOL held, const char *order) {
	if (held) return;
	fprintf(stderr, "neon swiftui host: %s\n", order);
	abort();
}
int niRunApp(void) {
	require(s_container != NULL, "niRunApp before nimAttach");
	require(s_mount.fn != NULL, "niRunApp before niRegisterApp");
	call(s_mount);
	return 0;
}
void *nimAttach(void *parent, float scale, float width, float height) {
	void *root = neonOpenRoot(parent, scale, width, height);
	if (s_container) return root;
	s_container = root;
	s_width = width;
	s_height = height;
	return root;
}
void nimDetach(void *root) { neonCloseRoot(root); }
void nimResize(void *root, float scale, float width, float height) {
	neonTellMoves();
	neonSizeRoot(root, scale, width, height);
	if (root != s_container) return wake();
	s_width = width;
	s_height = height;
	call(s_resize);
}
void nimFrame(double timeMs) {
	require(s_container != NULL, "nimFrame before nimAttach");
	g_frameTime = timeMs;
	s_asked = NO;
	s_inFrame = YES;
	neonTellMoves();
	if (s_wanted) {
		s_wanted = NO;
		if (s_frame.fn) invoke(s_frame);
	}
	if (s_loop.fn) invoke(s_loop);
	else niLoopRun();
	s_inFrame = NO;
	neonSettle();
	if (s_wanted || neonMovesWait()) wake();
}
int niRequestFrame(void) {
	if (!s_requester.fn) return 0;
	s_wanted = YES;
	wake();
	return 1;
}
void nimSetFrameRequester(msClosure requester) { s_requester = requester; }
int nimStoredAccessibility(const char *name, const char *value) { return neonCountStored(name, value); }
void *nimLabelled(void *content, const char *label) { return neonLabelled(content, label); }
int nimLayoutsBuilt(void) { return 0; } // SwiftUI lays its text out itself and tells no count.
void nimShutdown(void) {
	neonStopMoves();
	if (s_teardown.fn) invoke(s_teardown);
}
#else
void neonTerminated(void) { if (s_teardown.fn) invoke(s_teardown); }
int niRunApp(void) {
	loopStart();
	neonRun();
	return 0;
}
void neonMount(void *container, float width, float height) {
	s_container = container;
	s_width = width;
	s_height = height;
	call(s_mount);
}
#endif
void niSetTouchHandler(msClosure handler) { s_touch = handler; }
void niSetScrollHandler(msClosure handler) { s_scroll = handler; }
void niInvokeClosure(msClosure c) { call(c); }

void *niContainerView(void) { return s_container; }
float niScreenWidth(void) { return s_width; }
float niScreenHeight(void) { return s_height; }

double niProgramTime(double touchTimeMs) { return msTimeMonotonic() + (touchTimeMs - NSProcessInfo.processInfo.systemUptime * 1000.0); }


