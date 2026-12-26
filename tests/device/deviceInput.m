#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include "deviceInput.h"

static NSWindow *window(void) {
	for (NSWindow *w in NSApp.windows) if (w.visible && w.canBecomeKeyWindow) return w;
	return nil;
}

int32_t diActive(void) { return NSApp.isActive && window().isKeyWindow; }

void diActivate(void) {
	[NSApp activateIgnoringOtherApps:YES];
	[window() makeKeyAndOrderFront:nil];
}

// NSEvent reads its window from this undocumented CGEvent field (ion examples/inputProbeMacos.m); a key made with
// keyEventWithType: is swallowed by a greyed menu item, and a keyboard's is not.
static const CGEventField kWindowNumberField = (CGEventField)51;

void diKey(int32_t keyCode, int32_t mods) {
	CGEventFlags f = 0;
	if (mods & 1) f |= kCGEventFlagMaskShift | 0x0002;
	if (mods & 4) f |= kCGEventFlagMaskAlternate | 0x0020;
	if (mods & 8) f |= kCGEventFlagMaskCommand | 0x0008;
	for (int i = 0; i < 2; i++) {
		CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)keyCode, i == 0);
		CGEventSetFlags(e, f);
		CGEventSetIntegerValueField(e, kCGKeyboardEventKeyboardType, LMGetKbdType());
		CGEventSetIntegerValueField(e, kWindowNumberField, window().windowNumber);
		[NSApp postEvent:[NSEvent eventWithCGEvent:e] atStart:NO];
		CFRelease(e);
	}
}

static NSPoint inWindow(double x, double y) {
	NSView *content = window().contentView;
	return [content convertPoint:NSMakePoint(x, content.isFlipped ? y : content.bounds.size.height - y) toView:nil];
}

static NSPoint s_at;

static void postMouse(NSEventType type, CGEventType cg, int32_t dx, int32_t dy) {
	NSEvent *e = [NSEvent mouseEventWithType:type location:s_at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
		windowNumber:window().windowNumber context:nil eventNumber:0 clickCount:1 pressure:0];
	CGEventRef c = CGEventCreateCopy(e.CGEvent);
	CGEventSetType(c, cg);
	CGEventSetIntegerValueField(c, kCGMouseEventDeltaX, dx);
	CGEventSetIntegerValueField(c, kCGMouseEventDeltaY, dy);
	[NSApp postEvent:[NSEvent eventWithCGEvent:c] atStart:NO];
	CFRelease(c);
}

void diButton(double x, double y, int32_t down) {
	s_at = inWindow(x, y);
	NSPoint screen = [window() convertPointToScreen:s_at];
	if (down) CGWarpMouseCursorPosition(CGPointMake(screen.x, NSHeight(NSScreen.screens[0].frame) - screen.y));
	postMouse(down ? NSEventTypeLeftMouseDown : NSEventTypeLeftMouseUp, down ? kCGEventLeftMouseDown : kCGEventLeftMouseUp, 0, 0);
}

void diMoveBy(int32_t dx, int32_t dy) { postMouse(NSEventTypeMouseMoved, kCGEventMouseMoved, dx, dy); }

void diPress(double x, double y, int32_t mods) {
	NSPoint p = inWindow(x, y);
	for (int i = 0; i < 2; i++) {
		[NSApp postEvent:[NSEvent mouseEventWithType:(i == 0 ? NSEventTypeLeftMouseDown : NSEventTypeLeftMouseUp) location:p
			modifierFlags:(mods & 1 ? NSEventModifierFlagShift : 0) timestamp:NSProcessInfo.processInfo.systemUptime
			windowNumber:window().windowNumber context:nil eventNumber:0 clickCount:1 pressure:(i == 0 ? 1 : 0)] atStart:NO];
	}
}

static NSMenu *opened(const char *title) {
	NSMenu *menu = [NSApp.mainMenu itemWithTitle:@(title)].submenu;
	for (NSMenuItem *top in NSApp.mainMenu.itemArray) if (menu == nil && [top.submenu.title isEqualToString:@(title)]) menu = top.submenu;
	[menu update];
	return menu;
}

int32_t diMenuEnabled(const char *menu, const char *title) {
	NSMenuItem *item = [opened(menu) itemWithTitle:@(title)];
	return item == nil ? -1 : item.enabled;
}

void diMenuClick(const char *menu, const char *title) {
	NSMenu *m = opened(menu);
	NSInteger i = [m indexOfItemWithTitle:@(title)];
	if (i >= 0 && [m itemAtIndex:i].enabled) [m performActionForItemAtIndex:i];
}
