#import <AppKit/AppKit.h>
#include "holdFirstFrame.h"

int holdFirstFrameWindowsVisible(void) {
	int visible = 0;
	for (NSWindow *window in NSApp.windows) { if (window.isVisible) { visible++; } }
	return visible;
}
