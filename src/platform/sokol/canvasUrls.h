#ifndef NEON_CANVAS_URLS_H
#define NEON_CANVAS_URLS_H

#include "../native/app.h"

// The mobile canvas hosts (ios/canvasUrls.m, android/canvasApp.c): each URL that opens the running app, from Void's handler.
void niCanvasWatchUrls(msClosure handler);
const char *niCanvasOpenedUrl(void);

#endif
