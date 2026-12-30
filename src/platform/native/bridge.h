#ifndef NEON_NATIVE_BRIDGE_H
#define NEON_NATIVE_BRIDGE_H

#include <stdint.h>

#ifndef MS_CLOSURE_DEFINED
#define MS_CLOSURE_DEFINED
typedef struct {
	void *fn;
	void *env;
} msClosure;
#endif

// --- views ---
void *niViewCreate(void);
void  niViewSetTag(void *view, int32_t tag);
void  niViewSetPressable(void *view);
void *niTextCreate(void);
void  niAddChild(void *parent, void *child);
void  niBringChildToFront(void *child);
void  niRemoveFromParent(void *child);
void  niViewRelease(void *view);
void  niSetFrame(void *view, float x, float y, float w, float h);
// Apply the CSS-centred axis-aligned affine transform; translation is in points.
// Keep niSetFrame and scroll metrics in untransformed layout coordinates.
void  niSetTransform(void *view, float scaleX, float scaleY, float translateX, float translateY);
void  niSetRotation(void *view, float degrees);
void  niSetBackgroundColor(void *view, float r, float g, float b, float a);
void  niSetCornerRadius(void *view, float radius);
void  niSetOpacity(void *view, float opacity);
void *niScrollCreate(void);
void  niScrollSetTag(void *scroll, int32_t tag);
void  niScrollSetContentSize(void *scroll, float w, float h);
void  niScrollTo(void *scroll, float x, float y, int animated);
void  niScrollSetOption(void *scroll, const char *name, const char *value);
// Shift moves the offset without animation, keeps a fling going, and waits for a frame
// write's pending layout pass; the offset reads include a shift still waiting.
void  niScrollShift(void *scroll, float dx, float dy);
float niScrollOffsetX(void *scroll);
float niScrollOffsetY(void *scroll);

// --- text ---
void  niSetText(void *label, const char *s);
void  niSetTextColor(void *label, float r, float g, float b, float a);
void  niSetFont(void *label, float size, int bold);
// A font file under a name of the app's own, for fontFamily to give: 0 when the platform reads no font in it.
int   niRegisterFace(const char *family, int weight, int italic, const uint8_t *file, int32_t length);
void  niMeasureText(void *label, float maxWidth);
float niMeasuredW(void);
float niMeasuredH(void);
int32_t niMeasureInWindow(void *view);
double niMeasurementX(void);
double niMeasurementY(void);
double niMeasurementW(void);
double niMeasurementH(void);

void *niInputCreate(void);
void *niTextAreaCreate(void); // the multiline TextInput: same props and control phases
void *niImageCreate(void);
// Image fetches in flight on this host (macOS, iOS); -1 where the host does not count them (Android).
int niImagesLoading(void);
void  niControlSetTag(void *control, int32_t tag);
void  niSetProp(void *view, const char *name, const char *value);
void  niSetFocused(void *control, int focused);
void  niAccessibilityFocus(void *view);
void  niSetControlHandler(msClosure handler);
int   niLastControlTag(void);
int   niLastControlPhase(void); // 0 change text, 1 focus, 2 blur, 3 submit, 4 value change, 5 load, 6 error, 7 request close, 9 selection change ("start,end"), 10 load start, 11 message, 12 should start load (the handler answers by writing the `loadDecision` prop before it returns), 13 progress, 14 end, 15 accessibility action (the value is the action name)
const char *niLastControlValue(void);
float niLastControlWidth(void);
float niLastControlHeight(void);

void  niSetEnvironmentHandler(msClosure handler);
float niKeyboardHeight(void);
int   niColorScheme(void); // 0 light, 1 dark

// --- events ---
// Every touch phase fires the one handler; the tag routes to the MS-side
// registry. The last phase's tag is readable from the () => void closure
// (msClosure carries no args).
void niSetTouchHandler(msClosure handler);
int  niLastTouchTag(void);
int  niLastTouchPhase(void); // 0 = down, 1 = up, 2 = press, 3 = cancel, 4 = move
// Window coordinates in points and a millisecond clock shared by every phase of a touch.
float niLastTouchX(void);
float niLastTouchY(void);
double niLastTouchTime(void);
// A touch's time on performance.now()'s clock, which leaves the OS's once a held clock was released.
double niProgramTime(double touchTimeMs);
// The view that holds the touch; a blocking holder keeps ancestor scroll views from taking it.
void niSetResponder(void *view, int blockNativeResponder);
void niClearResponder(void);
void  niSetScrollHandler(msClosure handler);
int   niLastScrollTag(void);
int   niLastScrollPhase(void); // 0 scroll, 1 begin drag, 2 end drag, 3 momentum begin, 4 momentum end, 5 refresh
float niLastScrollX(void);
float niLastScrollY(void);
float niLastScrollWidth(void);
float niLastScrollHeight(void);
float niLastScrollContentWidth(void);
float niLastScrollContentHeight(void);

// --- app lifecycle ---
void  niRegisterApp(msClosure mount);
void  niSetResizeHandler(msClosure handler);
void  niSetTeardownHandler(msClosure handler);
void  niSetLoopHandler(msClosure handler);
void  niSetFrameHandler(msClosure handler);
int   niRequestFrame(void); // 1 when a display-synchronised frame is scheduled, 0 when unsupported
double niFrameTime(void);  // the running frame's display timestamp on performance.now()'s clock (iOS target presentation, Android vsync)
int   niRunApp(void);
void *niContainerView(void);
float niScreenWidth(void);
float niScreenHeight(void);
// How far the unsafe areas (status bar, notch, home indicator) reach into the container, in points;
// edge 0 top, 1 right, 2 bottom, 3 left. Zero while the container sits inside the safe area.
float niSafeAreaInset(int edge);

// --- hot reload (Android HCR builds) ---
void  niSetReloadPoll(msClosure poll);

#endif
