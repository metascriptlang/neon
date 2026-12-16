#import <UIKit/UIKit.h>
#include "../native/app.h"
#import "modules.h"
#include "../../../../void/src/host/iosApp.h"
#include <stdlib.h>
#include <string.h>

static msClosure s_handler;
static char *g_url;
static BOOL g_active;

static void invoke(msClosure c) {
	if (!c.fn) return;
	if (c.env) ((void (*)(void *))c.fn)(c.env);
	else ((void (*)(void))c.fn)();
}

// UIKit hands the launch URL to the delegate as well; until the app first becomes active, that one is the initial URL
// Linking already answers, as Neon's own delegate drops it (app.m niLinkingOpened).
static void opened(void *raw) {
	NSURL *url = (__bridge NSURL *)raw;
	if (!g_active && [url.absoluteString isEqualToString:niLinkingInitial()]) return;
	free(g_url);
	g_url = strdup(url.absoluteString.UTF8String);
	invoke(s_handler);
}

void niCanvasWatchUrls(msClosure handler) {
	s_handler = handler;
	[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
		usingBlock:^(NSNotification *note) { g_active = YES; }];
	voidIosSetUrlHandler(opened);
}

const char *niCanvasOpenedUrl(void) {
	return g_url ? g_url : "";
}
