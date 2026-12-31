#ifndef NEON_SWIFTUI_GLUE_H
#define NEON_SWIFTUI_GLUE_H

#include <stdbool.h>
#include <stdint.h>
#include <TargetConditionals.h>
#include "../apple/fontFace.h"
#include "../native/layerMotion.h"
#include "../apple/svg.h"
#ifdef __OBJC__
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#import "../macos/input.h"
// What src/platform/macos/bridge.m accessibilityRole answers, nil for a node that names no role.
NSAccessibilityRole _Nullable neonSpokenRole(NSString * _Nullable role, NSString * _Nullable accessibilityRole);
void neonForeignTag(NSView *view, int32_t tag);
void neonForeignProp(NSView *view, const char *name, const char *value);
void neonForeignRelease(NSView *view);
#elif TARGET_OS_IOS
#import <UIKit/UIKit.h>
#import "../ios/input.h"
void neonForeignTag(UIView *view, int32_t tag);
void neonForeignProp(UIView *view, const char *name, const char *value);
void neonForeignRelease(UIView *view);
// src/platform/ios/linking.m and app.m
void niLinkingLaunched(NSDictionary * _Nonnull launchOptions);
void niLinkingOpened(NSURL * _Nonnull url);
void niLinkingActive(void);
#else
#import <Foundation/Foundation.h>
// src/platform/ios/modules.m
NSString * _Nonnull niModuleCall(NSString * _Nonnull name, NSString * _Nonnull arg);
#endif
#endif

// What the Swift files call. Everything runs on the main thread.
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
// Points in the window; the time counts from the system's start.
void neonTouch(int32_t tag, int32_t phase, float x, float y, double timeMs);
void neonScrolled(int32_t tag, int32_t phase, float x, float y, float w, float h, float contentW, float contentH);
// A kind of src/platform/native/app.h.
void neonAppEvent(int32_t kind, const char *value);
void neonControl(int32_t tag, int32_t phase, const char *value, float w, float h);

#if TARGET_OS_OSX
// Asks for a frame in which nothing but what waits is told.
void neonWake(void);
#endif
#if TARGET_OS_WATCH
#include <CoreGraphics/CoreGraphics.h>
// What a <Void> hears, as src/platform/native/voidArea.h counts events, in pixels: 0 its size, else the one finger.
typedef void (*NeonAreaEvent)(void *node, int32_t event, float x, float y, float scale);
void *neonAreaCreate(NeonAreaEvent heard);
void neonAreaShow(void *node, CGImageRef picture);
#endif

// What the Swift files give back. neonSettle runs when the program has finished a turn.
void neonSettle(void);
#if TARGET_OS_OSX
void *neonOpenRoot(void *parent, float scale, float width, float height);
void neonSizeRoot(void *root, float scale, float width, float height);
void neonCloseRoot(void *root);
// Moves of the mouse and of a scroller that wait for the frame (moves.swift).
void neonTellMoves(void);
bool neonMovesWait(void);
void neonStopMoves(void);
int32_t neonCountStored(const char *name, const char *value);
void *neonLabelled(void *content, const char *label);
#else
// Runs the app, and returns when it has ended.
void neonRun(void);
void neonTerminated(void);
#endif

// Answers a command of src/platform/native/appServices.ms with a string the caller frees.
char *neonAppCall(const char *name, const char *arg);

#endif
