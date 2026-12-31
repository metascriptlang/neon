#ifndef NEON_NATIVE_VOID_AREA_H
#define NEON_NATIVE_VOID_AREA_H

#include "bridge.h"

// A <Void>'s native view: Void draws into its layer (a CAMetalLayer on iOS, a layer Void adds to the view on macOS) through viewCreate.
void *niVoidAreaCreate(void);
long long niVoidAreaLayer(void *view);

// One handler for every area view; the event it reports is read through niLastVoidArea*.
// Event 0 is a resize to a drawable size in pixels; 1..4 are touches began, moved, ended and
// cancelled, listing every touch on the view in pixels, with the ones this event changed.
void niSetVoidAreaHandler(msClosure handler);
void *niLastVoidAreaView(void);
int niLastVoidAreaEvent(void);
int niLastVoidAreaWidth(void);
int niLastVoidAreaHeight(void);
float niLastVoidAreaScale(void);
int niLastVoidAreaTouchCount(void);
long long niLastVoidAreaTouchId(int index);
float niLastVoidAreaTouchX(int index);
float niLastVoidAreaTouchY(int index);
int niLastVoidAreaTouchChanged(int index);

// macOS alone: event 5 is the mouse over the area, in pixels. A button counts from 1, a modifier is a bit of AreaKeyMod.
enum { NI_AREA_DOWN, NI_AREA_UP, NI_AREA_MOTION, NI_AREA_WHEEL, NI_AREA_LEAVE };
enum { NI_AREA_KIND, NI_AREA_X, NI_AREA_Y, NI_AREA_DX, NI_AREA_DY, NI_AREA_LINES, NI_AREA_BUTTON, NI_AREA_MODS, NI_AREA_POINTER_FIELDS };
double niLastVoidAreaPointer(int field);
// Called while event 5 is a wheel: something in the area took it.
void niVoidAreaTookWheel(int taken);

#endif
