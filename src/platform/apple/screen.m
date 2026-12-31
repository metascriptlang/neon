#import <TargetConditionals.h>
#include "screen.h"

#if TARGET_OS_WATCH
#import <WatchKit/WatchKit.h>

double neonScreenScale(void) { return WKInterfaceDevice.currentDevice.screenScale; }
double neonScreenWidth(void) { return WKInterfaceDevice.currentDevice.screenBounds.size.width; }
double neonScreenHeight(void) { return WKInterfaceDevice.currentDevice.screenBounds.size.height; }
#elif TARGET_OS_IOS
#import <UIKit/UIKit.h>

double neonScreenScale(void) { return UIScreen.mainScreen.scale; }
double neonScreenWidth(void) { return UIScreen.mainScreen.bounds.size.width; }
double neonScreenHeight(void) { return UIScreen.mainScreen.bounds.size.height; }
#else
#import <AppKit/AppKit.h>

double neonScreenScale(void) {
	NSScreen *screen = NSScreen.mainScreen;
	return screen == nil ? 1 : screen.backingScaleFactor;
}
double neonScreenWidth(void) { return NSScreen.mainScreen.frame.size.width; }
double neonScreenHeight(void) { return NSScreen.mainScreen.frame.size.height; }
#endif
