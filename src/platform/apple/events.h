// The program's handlers and the last event of each kind, as src/platform/native/bridge.h reads them. Each bridge holds
// its own copy and a build has one bridge. A host fills the event in, then calls the handler.
#ifndef NEON_APPLE_EVENTS_H
#define NEON_APPLE_EVENTS_H

#include <stdlib.h>
#include <string.h>
#include "../native/bridge.h"

static msClosure s_mount, s_touch, s_resize, s_scroll, s_teardown, s_loop, s_frame, s_control, s_environment;
static int g_touchTag = 0, g_touchPhase = 0;
static float g_touchX = 0, g_touchY = 0;
static double g_touchTime = 0;
static int g_scrollTag = 0, g_scrollPhase = 0;
static float g_scrollX = 0, g_scrollY = 0, g_scrollW = 0, g_scrollH = 0, g_scrollContentW = 0, g_scrollContentH = 0;
static int g_controlTag = 0, g_controlPhase = 0;
static char *g_controlValue = NULL;
static float g_controlW = 0, g_controlH = 0;
static double g_frameTime = 0;

static void invoke(msClosure c) {
	if (c.env) ((void (*)(void *))c.fn)(c.env);
	else ((void (*)(void))c.fn)();
}

static inline void holdControl(int tag, int phase, const char *value, float width, float height) {
	free(g_controlValue);
	g_controlValue = strdup(value);
	g_controlTag = tag;
	g_controlPhase = phase;
	g_controlW = width;
	g_controlH = height;
}

void niRegisterApp(msClosure mount) { s_mount = mount; }
void niSetResizeHandler(msClosure handler) { s_resize = handler; }
void niSetTeardownHandler(msClosure handler) { s_teardown = handler; }
void niSetLoopHandler(msClosure handler) { s_loop = handler; }
void niSetFrameHandler(msClosure handler) { s_frame = handler; }
void niSetControlHandler(msClosure handler) { s_control = handler; }
void niSetEnvironmentHandler(msClosure handler) { s_environment = handler; }

double niFrameTime(void) { return g_frameTime; }
int niLastTouchTag(void) { return g_touchTag; }
int niLastTouchPhase(void) { return g_touchPhase; }
float niLastTouchX(void) { return g_touchX; }
float niLastTouchY(void) { return g_touchY; }
double niLastTouchTime(void) { return g_touchTime; }
int niLastScrollTag(void) { return g_scrollTag; }
int niLastScrollPhase(void) { return g_scrollPhase; }
float niLastScrollX(void) { return g_scrollX; }
float niLastScrollY(void) { return g_scrollY; }
float niLastScrollWidth(void) { return g_scrollW; }
float niLastScrollHeight(void) { return g_scrollH; }
float niLastScrollContentWidth(void) { return g_scrollContentW; }
float niLastScrollContentHeight(void) { return g_scrollContentH; }
int niLastControlTag(void) { return g_controlTag; }
int niLastControlPhase(void) { return g_controlPhase; }
const char *niLastControlValue(void) { return g_controlValue ? g_controlValue : ""; }
float niLastControlWidth(void) { return g_controlW; }
float niLastControlHeight(void) { return g_controlH; }

#endif
