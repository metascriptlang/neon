#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#include "harness.h"
#include "../../src/platform/native/bridge.h"
#include "../../src/platform/macos/handoff.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdatomic.h>
#import <objc/runtime.h>

typedef struct {
	char name[64];
	int x, y, width, height, r, g, b, tolerance, minCount, maxCount;
	BOOL count, same;
	int x2, y2;
} Expectation;

static const int kTolerance = 3;
static Expectation g_expectations[64];
static int g_expectationCount = 0;
static NSMutableDictionary<NSString *, NSValue *> *g_layouts;
static NSMutableArray<NSArray *> *g_centres, *g_sizes;

void harnessLayout(const char *name, float width, float height) {
	if (!g_layouts) g_layouts = [NSMutableDictionary dictionary];
	g_layouts[@(name)] = [NSValue valueWithSize:NSMakeSize(width, height)];
}

void harnessExpectCentre(const char *name, const char *layout, int left, int top, int r, int g, int b) {
	if (!g_centres) g_centres = [NSMutableArray array];
	[g_centres addObject:@[@(name), @(layout), @(left), @(top), @(r), @(g), @(b)]];
}

void harnessExpectSize(const char *layout, const char *text, float fontSize, int bold, float maxWidth) {
	if (!g_sizes) g_sizes = [NSMutableArray array];
	[g_sizes addObject:@[@(layout), @(text), @(fontSize), @(bold), @(maxWidth), @0]];
}

void harnessExpectLines(const char *layout, const char *text, float fontSize, int bold, float maxWidth, int lines) {
	if (!g_sizes) g_sizes = [NSMutableArray array];
	[g_sizes addObject:@[@(layout), @(text), @(fontSize), @(bold), @(maxWidth), @(lines)]];
}

// What the host's own text engine asks for: an NSLayoutManager on AppKit, and AppKit's string drawing on SwiftUI, whose
// lines are a point or so further apart; a label of AppKit's is drawn by it too, 2 points from each side.
static NSSize wantedSize(NSString *text, NSFont *font, CGFloat width, NSInteger lines) {
	if (NSClassFromString(@"NeonSwiftUIRoot")) {
		NSTextField *label = lines == 1 ? [NSTextField labelWithString:text] : [NSTextField wrappingLabelWithString:text];
		label.font = font;
		label.lineBreakMode = lines == 1 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
		label.maximumNumberOfLines = lines;
		NSSize size = [label.cell cellSizeForBounds:NSMakeRect(0, 0, width + 4, CGFLOAT_MAX)];
		return NSMakeSize(size.width - 4, size.height);
	}
	NSTextStorage *storage = [[NSTextStorage alloc] initWithString:text attributes:@{NSFontAttributeName: font}];
	NSLayoutManager *manager = [NSLayoutManager new];
	NSTextContainer *container = [[NSTextContainer alloc] initWithSize:NSMakeSize(width, CGFLOAT_MAX)];
	container.lineFragmentPadding = 0;
	container.maximumNumberOfLines = (NSUInteger)lines;
	if (lines > 0) container.lineBreakMode = NSLineBreakByTruncatingTail;
	[manager addTextContainer:container];
	[storage addLayoutManager:manager];
	[manager ensureLayoutForTextContainer:container];
	return [manager usedRectForTextContainer:container].size;
}

static int checkSize(NSArray *c) {
	NSValue *found = g_layouts[c[0]];
	if (!found) {
		printf("FAIL %-28s no layout was reported for it\n", [c[0] UTF8String]);
		return 1;
	}
	NSFont *font = [NSFont systemFontOfSize:[c[2] doubleValue] weight:[c[3] intValue] ? NSFontWeightBold : NSFontWeightRegular];
	NSSize want = wantedSize(c[1], font, [c[4] doubleValue], [c[5] intValue]), got = found.sizeValue;
	CGFloat point = 1, slack = 0.01;
	BOOL ok = got.width >= want.width - slack && got.width <= want.width + point + slack && got.height >= want.height - slack && got.height <= want.height + point + slack;
	printf("%s %-28s layout %.2fx%.2f, the text engine %.2fx%.2f, allowed up to one point above\n", ok ? "ok  " : "FAIL", [c[0] UTF8String],
		got.width, got.height, want.width, want.height);
	return ok ? 0 : 1;
}

int harnessIsCheck(void) { return [NSProcessInfo.processInfo.arguments containsObject:@"--check"] ? 1 : 0; }

static Expectation *push(const char *name) {
	if (g_expectationCount == 64) {
		fprintf(stderr, "harness: more than 64 expectations\n");
		exit(2);
	}
	Expectation *e = &g_expectations[g_expectationCount++];
	memset(e, 0, sizeof *e);
	snprintf(e->name, sizeof e->name, "%s", name);
	return e;
}

void harnessExpect(const char *name, int x, int y, int r, int g, int b) {
	Expectation *e = push(name);
	e->x = x;
	e->y = y;
	e->r = r;
	e->g = g;
	e->b = b;
}

void harnessExpectCount(const char *name, int x, int y, int width, int height, int r, int g, int b, int tolerance, int minCount, int maxCount) {
	Expectation *e = push(name);
	*e = (Expectation){.x = x, .y = y, .width = width, .height = height, .r = r, .g = g, .b = b, .tolerance = tolerance, .minCount = minCount, .maxCount = maxCount, .count = YES};
	snprintf(e->name, sizeof e->name, "%s", name);
}

void harnessExpectSame(const char *name, int x, int y, int x2, int y2, int width, int height, int allowed) {
	Expectation *e = push(name);
	*e = (Expectation){.maxCount = allowed, .x = x, .y = y, .x2 = x2, .y2 = y2, .width = width, .height = height, .same = YES};
	snprintf(e->name, sizeof e->name, "%s", name);
}

static NSWindow *windowTitled(const char *title) {
	NSString *wanted = @(title);
	for (NSWindow *window in NSApp.windows) {
		if ([window.title isEqualToString:wanted]) return window;
	}
	fprintf(stderr, "harness: no window titled \"%s\"\n", title);
	exit(2);
}

// The content's layers rendered by Core Animation into a bitmap at the backing scale: what the
// views draw, not what the window server composited.
static CGContextRef capture(NSWindow *window, CGFloat *scaleOut) {
	[window displayIfNeeded];
	[CATransaction flush];
	NSView *content = window.contentView;
	CGFloat scale = window.backingScaleFactor;
	size_t width = (size_t)ceil(content.bounds.size.width * scale), height = (size_t)ceil(content.bounds.size.height * scale);
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef ctx = CGBitmapContextCreate(NULL, width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	CGContextTranslateCTM(ctx, 0, (CGFloat)height);
	CGContextScaleCTM(ctx, scale, -scale);
	for (NSView *child in content.subviews) {
		if (!child.layer || child.hidden) continue;
		CGContextSaveGState(ctx);
		CGContextTranslateCTM(ctx, child.frame.origin.x, content.bounds.size.height - NSMaxY(child.frame));
		[child.layer renderInContext:ctx];
		CGContextRestoreGState(ctx);
	}
	*scaleOut = scale;
	return ctx;
}

static void pixel(CGContextRef ctx, CGFloat scale, int x, int y, int *r, int *g, int *b) {
	size_t width = CGBitmapContextGetWidth(ctx), height = CGBitmapContextGetHeight(ctx);
	size_t px = (size_t)((x + 0.5) * scale), py = (size_t)((y + 0.5) * scale);
	if (px >= width || py >= height) {
		*r = *g = *b = -1;
		return;
	}
	const unsigned char *data = CGBitmapContextGetData(ctx);
	const unsigned char *p = data + py * CGBitmapContextGetBytesPerRow(ctx) + px * 4;
	*r = p[0];
	*g = p[1];
	*b = p[2];
}

int harnessSample(const char *title) {
	NSWindow *window = windowTitled(title);
	printf("harness: window %ld\n", (long)window.windowNumber);
	CGFloat scale = 1;
	CGContextRef ctx = capture(window, &scale);
	int failures = 0;
	for (int i = 0; i < g_expectationCount; i++) {
		Expectation *e = &g_expectations[i];
		if (e->same) {
			const size_t row = CGBitmapContextGetBytesPerRow(ctx), length = (size_t)(e->width * scale) * 4;
			const unsigned char *data = CGBitmapContextGetData(ctx), *blank = data + (size_t)(e->y * scale) * row + (size_t)(e->x * scale) * 4 + length - 4;
			int others = 0, drawn = 0;
			for (int y = 0; y < e->height * scale; y++) {
				const unsigned char *a = data + (size_t)(e->y * scale + y) * row + (size_t)(e->x * scale) * 4;
				const unsigned char *b = data + (size_t)(e->y2 * scale + y) * row + (size_t)(e->x2 * scale) * 4;
				for (size_t at = 0; at < length; at += 4) {
					others += abs(a[at] - b[at]) > 8 || abs(a[at + 1] - b[at + 1]) > 8 || abs(a[at + 2] - b[at + 2]) > 8;
					drawn += memcmp(b + at, blank, 4) != 0;
				}
			}
			BOOL ok = drawn > 0 && others * 100 <= drawn * e->maxCount;
			if (!ok) failures++;
			printf("%s %-40s %d of %d drawn pixels differ\n", ok ? "ok  " : "FAIL", e->name, others, drawn);
			continue;
		}
		if (e->count) {
			int matched = 0;
			for (int y = e->y; y < e->y + e->height; y++) {
				for (int x = e->x; x < e->x + e->width; x++) {
					int r, g, b;
					pixel(ctx, scale, x, y, &r, &g, &b);
					if (abs(r - e->r) <= e->tolerance && abs(g - e->g) <= e->tolerance && abs(b - e->b) <= e->tolerance) matched++;
				}
			}
			BOOL ok = matched >= e->minCount && matched <= e->maxCount;
			if (!ok) failures++;
			printf("%s %-28s %d points near (%d,%d,%d), want %d..%d\n", ok ? "ok  " : "FAIL", e->name, matched, e->r, e->g, e->b, e->minCount, e->maxCount);
			continue;
		}
		int r, g, b;
		pixel(ctx, scale, e->x, e->y, &r, &g, &b);
		BOOL ok = abs(r - e->r) <= kTolerance && abs(g - e->g) <= kTolerance && abs(b - e->b) <= kTolerance;
		if (!ok) failures++;
		printf("%s %-28s (%3d,%3d) = %3d %3d %3d, want %3d %3d %3d\n", ok ? "ok  " : "FAIL", e->name, e->x, e->y, r, g, b, e->r, e->g, e->b);
	}
	for (NSArray *c in g_centres) {
		NSValue *found = g_layouts[c[1]];
		if (!found) {
			printf("FAIL %-28s no layout was reported for %s\n", [c[0] UTF8String], [c[1] UTF8String]);
			failures++;
			continue;
		}
		int x = [c[2] intValue] + (int)(found.sizeValue.width / 2), y = [c[3] intValue] + (int)(found.sizeValue.height / 2);
		int r, g, b;
		pixel(ctx, scale, x, y, &r, &g, &b);
		BOOL ok = abs(r - [c[4] intValue]) <= kTolerance && abs(g - [c[5] intValue]) <= kTolerance && abs(b - [c[6] intValue]) <= kTolerance;
		if (!ok) failures++;
		printf("%s %-28s (%3d,%3d) = %3d %3d %3d, want %3d %3d %3d\n", ok ? "ok  " : "FAIL", [c[0] UTF8String], x, y, r, g, b, [c[4] intValue], [c[5] intValue], [c[6] intValue]);
	}
	for (NSArray *c in g_sizes) failures += checkSize(c);
	fflush(stdout);
	CGContextRelease(ctx);
	g_expectationCount = 0;
	[g_centres removeAllObjects];
	[g_sizes removeAllObjects];
	return failures;
}

static NSPoint windowPoint(NSWindow *window, int x, int y) {
	return NSMakePoint(x, window.contentView.bounds.size.height - y);
}

static void post(NSWindow *window, NSEventType type, int x, int y) {
	NSEvent *event = [NSEvent mouseEventWithType:type location:windowPoint(window, x, y) modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
		windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
	[NSApp postEvent:event atStart:NO];
}

void harnessPointer(const char *title, int kind, int x, int y) {
	NSWindow *window = windowTitled(title);
	NSEventType type = kind == 0 ? NSEventTypeLeftMouseDown : kind == 1 ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDragged;
	post(window, type, x, y);
}

void harnessClick(const char *title, int x, int y) {
	harnessPointer(title, 0, x, y);
	harnessPointer(title, 1, x, y);
}

// An NSEvent made from a CGEvent has no window, so its locationInWindow is the CG location in screen
// space; placing that location at the window point lets -[NSWindow sendEvent:] hit-test the right view.
void harnessWheel(const char *title, int x, int y, int points) {
	NSWindow *window = windowTitled(title);
	NSPoint at = windowPoint(window, x, y);
	CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
	CGEventRef cg = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, points);
	CGEventSetLocation(cg, CGPointMake(at.x, top - at.y));
	NSEvent *event = [NSEvent eventWithCGEvent:cg];
	CFRelease(cg);
	[window sendEvent:event];
}

int harnessDrawables(void) {
	static atomic_int given;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		Method next = class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable));
		id (*original)(id, SEL) = (id (*)(id, SEL))method_getImplementation(next);
		method_setImplementation(next, imp_implementationWithBlock(^id(id layer) {
			atomic_fetch_add(&given, 1);
			return original(layer, @selector(nextDrawable));
		}));
	});
	return atomic_load(&given);
}

int harnessPostKeys(const char *title, const char *keys) {
	NSWindow *window = windowTitled(title);
	NSString *all = @(keys);
	for (NSUInteger i = 0; i < all.length; i++) {
		NSString *ch = [all substringWithRange:NSMakeRange(i, 1)];
		unichar c = [ch characterAtIndex:0];
		unsigned short code = c == '\n' ? 36 : c == '\b' ? 51 : c == 0x1b ? 53 : 0;
		NSString *chars = c == '\n' ? @"\r" : c == '\b' ? [NSString stringWithFormat:@"%C", (unichar)NSDeleteCharacter] : ch;
		for (int down = 1; down >= 0; down--) {
			NSEvent *event = [NSEvent keyEventWithType:down ? NSEventTypeKeyDown : NSEventTypeKeyUp location:NSZeroPoint modifierFlags:0
				timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil characters:chars
				charactersIgnoringModifiers:chars isARepeat:NO keyCode:code];
			[NSApp postEvent:event atStart:NO];
		}
	}
	return (int)all.length;
}

static NSTextView *focusedText(NSWindow *window) {
	NSResponder *at = window.firstResponder;
	return [at isKindOfClass:NSTextView.class] ? (NSTextView *)at : nil;
}

static NSTextView *requireFocusedText(const char *title) {
	NSTextView *view = focusedText(windowTitled(title));
	if (!view) {
		fprintf(stderr, "harness: no text view has the focus in \"%s\"\n", title);
		exit(2);
	}
	return view;
}

void harnessCompose(const char *title, const char *marked) {
	NSString *text = @(marked);
	[requireFocusedText(title) setMarkedText:text selectedRange:NSMakeRange(text.length, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
}

void harnessCommit(const char *title, const char *text) {
	[requireFocusedText(title) insertText:@(text) replacementRange:NSMakeRange(NSNotFound, 0)];
}

int harnessFocusedText(const char *title) { return focusedText(windowTitled(title)) ? 1 : 0; }

int harnessFocusedAutoCorrect(const char *title) {
	return requireFocusedText(title).automaticSpellingCorrectionEnabled ? 1 : 0;
}

int harnessDefaultAutoCorrect(void) {
	return [[NSTextView alloc] initWithFrame:NSZeroRect].automaticSpellingCorrectionEnabled ? 1 : 0;
}

int harnessFocusedFieldEditor(const char *title) {
	NSWindow *window = windowTitled(title);
	return requireFocusedText(title) == [window fieldEditor:NO forObject:nil] ? 1 : 0;
}

static void collectSwitches(NSView *view, NSMutableString *out) {
	if ([view isKindOfClass:NSSwitch.class]) [out appendString:((NSSwitch *)view).state == NSControlStateValueOn ? @"1" : @"0"];
	for (NSView *child in view.subviews) collectSwitches(child, out);
}

const char *harnessSwitchStates(const char *title) {
	static char states[64];
	NSMutableString *out = [NSMutableString string];
	collectSwitches(windowTitled(title).contentView, out);
	snprintf(states, sizeof states, "%s", out.UTF8String);
	return states;
}

static WKWebView *findWeb(NSView *view) {
	if ([view isKindOfClass:WKWebView.class]) return (WKWebView *)view;
	for (NSView *child in view.subviews) {
		WKWebView *found = findWeb(child);
		if (found) return found;
	}
	return nil;
}

static void *labelled(const char *title, const char *label) { return nimLabelled((__bridge void *)windowTitled(title).contentView, label); }

static NSBitmapImageRep *g_webShot = nil;
static NSSize g_webShotSize;

// A web view draws in WebKit's own process, so renderInContext does not see the page: WebKit snapshots it.
void harnessSnapshotWeb(const char *title) {
	g_webShot = nil;
	WKWebView *web = findWeb(windowTitled(title).contentView);
	if (!web) {
		fprintf(stderr, "harness: no WKWebView in \"%s\"\n", title);
		exit(2);
	}
	[web takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image, NSError *error) {
		(void)error;
		if (!image) return;
		g_webShotSize = image.size;
		g_webShot = [[NSBitmapImageRep alloc] initWithData:image.TIFFRepresentation];
	}];
}

int harnessWebPixel(int x, int y) {
	if (!g_webShot || g_webShotSize.width <= 0) return -1;
	NSInteger px = (NSInteger)(x * g_webShot.pixelsWide / g_webShotSize.width);
	NSInteger py = (NSInteger)(y * g_webShot.pixelsHigh / g_webShotSize.height);
	NSColor *color = [[g_webShot colorAtX:px y:py] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
	if (!color) return -1;
	return ((int)lround(color.redComponent * 255) << 16) | ((int)lround(color.greenComponent * 255) << 8) | (int)lround(color.blueComponent * 255);
}

static NSHashTable<NSView *> *g_watched;

static void watch(NSView *view) {
	if ([view isKindOfClass:WKWebView.class] || [view isKindOfClass:NSClassFromString(@"NeonVideo")]) [g_watched addObject:view];
	for (NSView *child in view.subviews) watch(child);
}

void harnessWatch(const char *title) {
	if (!g_watched) g_watched = [NSHashTable weakObjectsHashTable];
	@autoreleasepool { watch(windowTitled(title).contentView); }
}

int harnessLive(void) {
	@autoreleasepool { return (int)g_watched.allObjects.count; }
}

static const char *measured(void *view) {
	static char out[128];
	int32_t got = niMeasureInWindow(view);
	if (got != 1) snprintf(out, sizeof out, "%d", got);
	else snprintf(out, sizeof out, "%g,%g,%g,%g", niMeasurementX(), niMeasurementY(), niMeasurementW(), niMeasurementH());
	return out;
}

const char *harnessMeasure(const char *title, const char *label) {
	static char out[128];
	void *view = labelled(title, label);
	if (view) return measured(view);
	snprintf(out, sizeof out, "no view labelled %s", label);
	return out;
}

int harnessMeasureDetached(void) {
	void *view = niViewCreate();
	niSetFrame(view, 0, 0, 10, 10);
	int got = niMeasureInWindow(view);
	niViewRelease(view);
	return got;
}

int harnessHide(const char *title, const char *label) {
	id view = (__bridge id)labelled(title, label);
	if (![view isKindOfClass:NSView.class]) return 0;
	((NSView *)view).hidden = YES;
	return 1;
}

const char *harnessMeasureRoot(void) { return measured(niContainerView()); }

static id accessibleWithLabel(id node, NSString *label) {
	BOOL neon = [node isKindOfClass:NSClassFromString(@"NeonView")] || ![node isKindOfClass:NSView.class] || [node isKindOfClass:NSClassFromString(@"NeonSwiftUIRoot")];
	// A text field says that its cell is the element, and answers for it.
	if ([node isAccessibilityElement] || [node isKindOfClass:NSTextField.class]) {
		NSString *own = [node accessibilityLabel];
		id value = [node accessibilityValue];
		if ([own isEqualToString:label] || (own.length == 0 && [value isKindOfClass:NSString.class] && [value isEqualToString:label])) return node;
	}
	NSArray *children = neon ? [node accessibilityChildren] : [node subviews];
	for (id child in children) {
		id found = accessibleWithLabel(child, label);
		if (found) return found;
	}
	return nil;
}

static NSString *shown(id value) { return value ? [NSString stringWithFormat:@"%@", value] : @"-"; }

const char *harnessAccessibility(const char *title, const char *label) {
	static char out[256];
	// SwiftUI makes the elements of its own controls once a client has asked, and this process may be one.
	static dispatch_once_t asked;
	dispatch_once(&asked, ^{
		CFTypeRef windows = NULL;
		AXUIElementRef app = AXUIElementCreateApplication(getpid());
		if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &windows) == kAXErrorSuccess) CFRelease(windows);
		CFRelease(app);
	});
	id node = accessibleWithLabel(windowTitled(title).contentView, @(label));
	if (!node) return "none";
	NSString *line = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%d|%d|%d", [node accessibilityRole], shown([node accessibilityValue]),
		shown([node accessibilityMinValue]), shown([node accessibilityMaxValue]), shown([node accessibilityHelp]),
		[node isAccessibilityEnabled] ? 1 : 0, [node isAccessibilitySelected] ? 1 : 0, [node isAccessibilityExpanded] ? 1 : 0];
	snprintf(out, sizeof out, "%s", line.UTF8String);
	return out;
}

int harnessAccessibilityPress(const char *title, const char *label) {
	id node = accessibleWithLabel(windowTitled(title).contentView, @(label));
	return node && [node accessibilityPerformPress] ? 1 : 0;
}

int harnessAccessibilityAction(const char *title, const char *label, const char *actionLabel) {
	id node = accessibleWithLabel(windowTitled(title).contentView, @(label));
	for (NSAccessibilityCustomAction *action in [node accessibilityCustomActions]) {
		if ([action.name isEqualToString:@(actionLabel)]) return action.handler() ? 1 : 0;
	}
	return 0;
}
