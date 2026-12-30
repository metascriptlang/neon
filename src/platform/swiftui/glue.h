#ifndef NEON_SWIFTUI_GLUE_H
#define NEON_SWIFTUI_GLUE_H

#include <stdint.h>
#include "../apple/fontFace.h"

// What neonHost.swift calls. Everything runs on the main thread.
void MsMain(void);
void neonMount(void *container, float width, float height);
void neonResize(float width, float height);
// Points the system covers at each edge; may come before neonMount.
void neonSafeArea(float top, float right, float bottom, float left);
// Points the software keyboard covers of the window's bottom.
void neonKeyboard(float covered);
// 1 when the system is dark; may come before neonMount.
void neonScheme(int32_t dark);
// The frame niRequestFrame asked for, and how long until it shows.
void neonFrame(double untilShownMs);
void neonTouch(int32_t tag, int32_t phase, float x, float y);
void neonScrolled(int32_t tag, int32_t phase, float x, float y, float w, float h, float contentW, float contentH);
// A kind of src/platform/native/app.h.
void neonAppEvent(int32_t kind, const char *value);
void neonControl(int32_t tag, int32_t phase, const char *value, float w, float h);

// What neonHost.swift gives back: called when the program has finished a turn.
void neonSettle(void);

// Answers a command of src/platform/native/appServices.ms with a string the caller frees.
char *neonAppCall(const char *name, const char *arg);

#endif
