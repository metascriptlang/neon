// The program's loop on the main run loop, for a host that owns the process (UIKit, and SwiftUI on a phone or a watch).
// On a Mac Ion's window runs it once a frame instead.
#ifndef NEON_APPLE_RUN_LOOP_H
#define NEON_APPLE_RUN_LOOP_H

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include "runtime/promise/dispatch.h"
#include "../native/loop.h"
#include "events.h"

static CFRunLoopTimerRef g_loopTimer = NULL;

// What the host does once the loop has run and before it sleeps.
static void loopRan(void);

static void loopArm(int ms) {
	if (!g_loopTimer) return;
	CFAbsoluteTime at = ms < 0 ? [[NSDate distantFuture] timeIntervalSinceReferenceDate] : CFAbsoluteTimeGetCurrent() + ms / 1000.0;
	CFRunLoopTimerSetNextFireDate(g_loopTimer, at);
}

static void loopPump(CFRunLoopTimerRef timer, void *info) {
	(void)timer;
	(void)info;
	if (s_loop.fn) invoke(s_loop);
	else niLoopRun();
	loopRan();
	loopArm(niLoopNext());
}

// The dispatcher's kqueue turns readable when a worker's completion, an I/O event or a
// cross-thread post is pending, so a finished spawn wakes the loop without a touch or timer.
static void selectorReady(CFFileDescriptorRef selector, CFOptionFlags flags, void *info) {
	(void)flags;
	(void)info;
	loopPump(NULL, NULL);
	CFFileDescriptorEnableCallBacks(selector, kCFFileDescriptorReadCallBack);
}

static void loopStart(void) {
	(void)msGetDispatcher();
	CFTimeInterval never = [[NSDate distantFuture] timeIntervalSinceReferenceDate];
	g_loopTimer = CFRunLoopTimerCreate(kCFAllocatorDefault, never, never, 0, 0, loopPump, NULL);
	CFRunLoopAddTimer(CFRunLoopGetMain(), g_loopTimer, kCFRunLoopCommonModes);
	int fd = msGetDispatcherSelectorFd();
	if (fd < 0) {
		fprintf(stderr, "neon host: the dispatcher has no selector fd to wake the loop on\n");
		abort();
	}
	CFFileDescriptorRef selector = CFFileDescriptorCreate(kCFAllocatorDefault, fd, false, selectorReady, NULL);
	CFFileDescriptorEnableCallBacks(selector, kCFFileDescriptorReadCallBack);
	CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(kCFAllocatorDefault, selector, 0);
	CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
	CFRelease(source);
}

#endif
