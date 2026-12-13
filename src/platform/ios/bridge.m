#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#include "runtime/promise/dispatch.h"
#include "../native/bridge.h"
#import "component.h"
#import "modules.h"
#include "../native/loop.h"
#include "../native/layerMotion.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void setInputAccessoryID(UIView *input, const char *value);

static msClosure s_mount;
static msClosure s_touch;
static msClosure s_resize;
static msClosure s_scroll;
static msClosure s_teardown;
static msClosure s_loop;
static int g_scrollPhase = 0;
static int g_lastTag = 0;
static int g_scrollTag = 0;
static float g_scrollX = 0, g_scrollY = 0, g_scrollW = 0, g_scrollH = 0, g_scrollContentW = 0, g_scrollContentH = 0;
static int g_lastPhase = 0;
static float g_touchX = 0, g_touchY = 0;
static double g_touchTime = 0;
static __weak UIView *g_responderView = nil;
static UIView *g_container = nil;
static float g_measuredW = 0;
static float g_measuredH = 0;
static CFRunLoopTimerRef g_loopTimer = NULL;
static msClosure s_control;
static msClosure s_environment;
static int g_controlTag = 0, g_controlPhase = 0;
static char *g_controlValue = NULL;
static float g_controlW = 0, g_controlH = 0;
static float g_keyboardH = 0;
static int g_dark = 0;

static void loopArm(int ms) {
	if (!g_loopTimer) return;
	CFAbsoluteTime at = ms < 0 ? [[NSDate distantFuture] timeIntervalSinceReferenceDate] : CFAbsoluteTimeGetCurrent() + ms / 1000.0;
	CFRunLoopTimerSetNextFireDate(g_loopTimer, at);
}

static void invoke(msClosure c) {
	if (c.env) ((void (*)(void *))c.fn)(c.env);
	else ((void (*)(void))c.fn)();
}

static void loopPump(CFRunLoopTimerRef timer, void *info) {
	(void)timer;
	(void)info;
	if (s_loop.fn) invoke(s_loop);
	else niLoopRun();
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
		fprintf(stderr, "neon ios bridge: the dispatcher has no selector fd to wake the loop on\n");
		abort();
	}
	CFFileDescriptorRef selector = CFFileDescriptorCreate(kCFAllocatorDefault, fd, false, selectorReady, NULL);
	CFFileDescriptorEnableCallBacks(selector, kCFFileDescriptorReadCallBack);
	CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(kCFAllocatorDefault, selector, 0);
	CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
	CFRelease(source);
}

static void call0(msClosure c) {
	if (!c.fn) return;
	invoke(c);
	loopArm(0);
}

static BOOL performNeonAccessibilityAction(UIView *view, NSString *name);

// RN RCTView.m:414-467: activate, escape and magicTap route to the named action when the
// view declares it; increment and decrement always try theirs.
#define NEON_ACCESSIBILITY_ACTIONS \
	- (BOOL)accessibilityActivate { return performNeonAccessibilityAction(self, @"activate"); } \
	- (BOOL)accessibilityPerformMagicTap { return performNeonAccessibilityAction(self, @"magicTap"); } \
	- (BOOL)accessibilityPerformEscape { return performNeonAccessibilityAction(self, @"escape"); } \
	- (void)accessibilityIncrement { performNeonAccessibilityAction(self, @"increment"); } \
	- (void)accessibilityDecrement { performNeonAccessibilityAction(self, @"decrement"); }

@implementation NeonTouchView

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
}

NEON_ACCESSIBILITY_ACTIONS

// RN hitSlop: the touch target reaches past the bounds by the slop on each edge (within the
// superview, which hit-tests first).
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
	UIEdgeInsets slop = self.neonHitSlop;
	if (UIEdgeInsetsEqualToEdgeInsets(slop, UIEdgeInsetsZero)) return [super pointInside:point withEvent:event];
	CGRect area = UIEdgeInsetsInsetRect(self.bounds, UIEdgeInsetsMake(-slop.top, -slop.left, -slop.bottom, -slop.right));
	return CGRectContainsPoint(area, point);
}

// RN RCTViewComponentView: an accessible view without its own label speaks the
// labels of its subviews, joined with ", " (RCTRecursiveAccessibilityLabel).
static NSString *recursiveAccessibilityLabel(UIView *view) {
	NSMutableString *result = nil;
	for (UIView *subview in view.subviews) {
		if (subview.hidden) continue;
		NSString *label = subview.accessibilityLabel;
		if (!label) label = recursiveAccessibilityLabel(subview);
		if (label.length == 0) continue;
		if (!result) result = [NSMutableString string];
		if (result.length > 0) [result appendString:@", "];
		[result appendString:label];
	}
	return result;
}

- (NSString *)accessibilityLabel {
	NSString *label = super.accessibilityLabel;
	if (label) return label;
	if (self.isAccessibilityElement) return recursiveAccessibilityLabel(self);
	return nil;
}

@end

static void fail(const char *message) {
	fprintf(stderr, "neon ios bridge: %s\n", message);
	fflush(stderr);
	abort();
}

static char kNeonFontFamily;

static NSString *fontFamilyOf(UIView *view) {
	NSString *family = objc_getAssociatedObject(view, &kNeonFontFamily);
	return family ? family : @"";
}

static UIFont *neonFont(NSString *family, CGFloat size, BOOL bold, BOOL italic) {
	UIFont *font;
	if ([family isEqualToString:@"monospace"]) {
		font = [UIFont monospacedSystemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
		bold = NO;
	} else if (family.length) {
		font = [UIFont fontWithName:family size:size];
		if (!font) {
			char message[192];
			snprintf(message, sizeof message, "fontFamily \"%s\" names no installed font", family.UTF8String);
			fail(message);
		}
	} else {
		font = [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
		bold = NO;
	}
	UIFontDescriptorSymbolicTraits traits = 0;
	if (bold) traits |= UIFontDescriptorTraitBold;
	if (italic) traits |= UIFontDescriptorTraitItalic;
	if (traits) {
		UIFontDescriptor *styled = [font.fontDescriptor fontDescriptorWithSymbolicTraits:font.fontDescriptor.symbolicTraits | traits];
		if (styled) font = [UIFont fontWithDescriptor:styled size:size];
	}
	return font;
}

@interface NeonLabel : UILabel
@property (nonatomic, copy) NSArray<NSValue *> *neonSpanRanges;
@property (nonatomic, copy) NSArray<NSNumber *> *neonSpanTags;
@property (nonatomic) NSWritingDirection neonWritingDirection;
@property (nonatomic, copy) NSString *neonSpansText;
@end

@implementation NeonLabel

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
}

NEON_ACCESSIBILITY_ACTIONS

- (int)neonTagAt:(CGPoint)point {
	if (self.neonSpanTags.count == 0 || self.attributedText.length == 0) return (int)self.tag;
	NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:self.attributedText];
	NSLayoutManager *layout = [[NSLayoutManager alloc] init];
	NSTextContainer *container = [[NSTextContainer alloc] initWithSize:self.bounds.size];
	container.lineFragmentPadding = 0;
	container.maximumNumberOfLines = (NSUInteger)self.numberOfLines;
	container.lineBreakMode = self.lineBreakMode;
	[layout addTextContainer:container];
	[storage addLayoutManager:layout];
	CGRect used = [layout usedRectForTextContainer:container];
	CGPoint at = CGPointMake(point.x, point.y - MAX(0, (self.bounds.size.height - used.size.height) / 2));
	NSUInteger glyph = [layout glyphIndexForPoint:at inTextContainer:container];
	CGRect box = [layout boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:container];
	if (!CGRectContainsPoint(CGRectInset(box, -4, -4), at)) return (int)self.tag;
	NSUInteger index = [layout characterIndexForGlyphAtIndex:glyph];
	for (NSUInteger i = 0; i < self.neonSpanTags.count; i++) {
		if (NSLocationInRange(index, self.neonSpanRanges[i].rangeValue)) return self.neonSpanTags[i].intValue;
	}
	return (int)self.tag;
}

@end

@interface NeonRootTouchHandler : UIGestureRecognizer <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UITouch *primaryTouch;
@property (nonatomic) int primaryTag;
@end

@implementation NeonRootTouchHandler

- (instancetype)init {
	if ((self = [super initWithTarget:nil action:nil])) {
		self.cancelsTouchesInView = NO;
		self.delaysTouchesBegan = NO;
		self.delaysTouchesEnded = NO;
		self.delegate = self;
	}
	return self;
}

- (void)neonEmit:(int)phase {
	CGPoint at = [self.primaryTouch locationInView:nil];
	g_lastTag = self.primaryTag;
	g_lastPhase = phase;
	g_touchX = (float)at.x;
	g_touchY = (float)at.y;
	g_touchTime = self.primaryTouch.timestamp * 1000.0;
	call0(s_touch);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
	[super touchesBegan:touches withEvent:event];
	for (UITouch *touch in touches) {
		if (self.primaryTouch) { [self ignoreTouch:touch forEvent:event]; continue; }
		self.primaryTouch = touch;
		self.primaryTag = 0;
		for (UIView *at = touch.view; at; at = at.superview) {
			int tag = [at isKindOfClass:NeonLabel.class]
				? [(NeonLabel *)at neonTagAt:[touch locationInView:at]] : (int)at.tag;
			if (tag != 0) { self.primaryTag = tag; break; }
			if (at == self.view) break;
		}
		[self neonEmit:0];
	}
	self.state = UIGestureRecognizerStateBegan;
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
	[super touchesMoved:touches withEvent:event];
	if (![touches containsObject:self.primaryTouch]) return;
	[self neonEmit:4];
	self.state = UIGestureRecognizerStateChanged;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
	[super touchesEnded:touches withEvent:event];
	if (![touches containsObject:self.primaryTouch]) return;
	[self neonEmit:1];
	[self neonEmit:2];
	self.primaryTouch = nil;
	self.state = UIGestureRecognizerStateEnded;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
	[super touchesCancelled:touches withEvent:event];
	if (![touches containsObject:self.primaryTouch]) return;
	[self neonEmit:3];
	self.primaryTouch = nil;
	self.state = UIGestureRecognizerStateCancelled;
}

- (void)reset {
	[super reset];
	if (self.primaryTouch) { [self neonEmit:3]; self.primaryTouch = nil; }
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }

- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other {
	return ![other.view isDescendantOfView:self.view];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)other {
	return [self canBePreventedByGestureRecognizer:other];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
	if ([self canBePreventedByGestureRecognizer:other]) { self.enabled = NO; self.enabled = YES; }
	return NO;
}

@end

void neonAttachTouchHandler(UIView *view) {
	[view addGestureRecognizer:[[NeonRootTouchHandler alloc] init]];
}

static void emitControl(int tag, int phase, NSString *value, float width, float height) {
	if (tag == 0) return;
	free(g_controlValue);
	g_controlValue = strdup(value ? value.UTF8String : "");
	g_controlTag = tag;
	g_controlPhase = phase;
	g_controlW = width;
	g_controlH = height;
	call0(s_control);
}

void neonEmitControl(int tag, int phase, NSString *value, float width, float height) {
	emitControl(tag, phase, value, width, height);
}

static void publishEnvironment(float keyboard, int dark) {
	if (keyboard == g_keyboardH && dark == g_dark) return;
	g_keyboardH = keyboard;
	g_dark = dark;
	call0(s_environment);
}

@interface NeonInput : UITextField <UITextFieldDelegate>
@property (nonatomic) BOOL neonWriting;
@property (nonatomic) BOOL neonBlurOnSubmit;
@property (nonatomic) BOOL neonAutoFocus;
@property (nonatomic) NSInteger neonMaxLength;
@property (nonatomic) UIEdgeInsets neonInsets;
@end

@implementation NeonInput

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.delegate = self;
		self.neonBlurOnSubmit = YES;
		self.neonMaxLength = -1;
		self.textColor = [UIColor whiteColor];
		self.font = [UIFont systemFontOfSize:17];
		[self addTarget:self action:@selector(neonChanged) forControlEvents:UIControlEventEditingChanged];
	}
	return self;
}

- (CGRect)textRectForBounds:(CGRect)bounds { return UIEdgeInsetsInsetRect([super textRectForBounds:bounds], self.neonInsets); }
- (CGRect)editingRectForBounds:(CGRect)bounds { return UIEdgeInsetsInsetRect([super editingRectForBounds:bounds], self.neonInsets); }
- (CGRect)placeholderRectForBounds:(CGRect)bounds { return UIEdgeInsetsInsetRect([super placeholderRectForBounds:bounds], self.neonInsets); }

- (CGSize)sizeThatFits:(CGSize)size {
	CGSize fit = [super sizeThatFits:size];
	return CGSizeMake(fit.width + self.neonInsets.left + self.neonInsets.right, fit.height + self.neonInsets.top + self.neonInsets.bottom);
}

- (void)neonChanged {
	if (!self.neonWriting) emitControl((int)self.tag, 0, self.text, 0, 0);
}

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
	if (self.window && self.neonAutoFocus) dispatch_async(dispatch_get_main_queue(), ^{ [self becomeFirstResponder]; });
}

- (void)textFieldDidChangeSelection:(UITextField *)field {
	if (self.neonWriting) return;
	UITextRange *range = field.selectedTextRange;
	if (!range) return;
	NSInteger start = [field offsetFromPosition:field.beginningOfDocument toPosition:range.start];
	NSInteger end = [field offsetFromPosition:field.beginningOfDocument toPosition:range.end];
	emitControl((int)self.tag, 9, [NSString stringWithFormat:@"%ld,%ld", (long)start, (long)end], 0, 0);
}

- (void)neonSelect:(const char *)value {
	long start = 0, end = 0;
	if (sscanf(value, "%ld,%ld", &start, &end) != 2) return;
	UITextPosition *from = [self positionFromPosition:self.beginningOfDocument offset:MIN(start, (long)self.text.length)];
	UITextPosition *to = [self positionFromPosition:self.beginningOfDocument offset:MIN(end, (long)self.text.length)];
	if (!from || !to) return;
	self.neonWriting = YES;
	self.selectedTextRange = [self textRangeFromPosition:from toPosition:to];
	self.neonWriting = NO;
}

- (void)textFieldDidBeginEditing:(UITextField *)field { emitControl((int)self.tag, 1, self.text, 0, 0); }
- (void)textFieldDidEndEditing:(UITextField *)field { emitControl((int)self.tag, 2, self.text, 0, 0); }

- (BOOL)textFieldShouldReturn:(UITextField *)field {
	emitControl((int)self.tag, 3, self.text, 0, 0);
	if (self.neonBlurOnSubmit) [self resignFirstResponder];
	return NO;
}

- (BOOL)textField:(UITextField *)field shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
	if (self.neonMaxLength < 0) return YES;
	return (NSInteger)(field.text.length - range.length + string.length) <= self.neonMaxLength;
}

@end

static int imagesInFlight = 0;

int niImagesLoading(void) { return imagesInFlight; }

@interface NeonImage : UIImageView
@property (nonatomic, copy) NSString *neonUri;
@property (nonatomic, strong) UIImage *neonRaw;
@property (nonatomic) CGFloat neonBlur;
@property (nonatomic) BOOL neonRepeat;
@end

// RN blurRadius: a Gaussian blur of the decoded image, cropped back to its own extent.
static UIImage *blurredImage(UIImage *image, CGFloat radius) {
	CIImage *input = image.CIImage ?: [CIImage imageWithCGImage:image.CGImage];
	if (!input) return image;
	CIFilter *blur = [CIFilter filterWithName:@"CIGaussianBlur"];
	[blur setValue:[input imageByClampingToExtent] forKey:kCIInputImageKey];
	[blur setValue:@(radius * image.scale) forKey:kCIInputRadiusKey];
	CIImage *output = [blur.outputImage imageByCroppingToRect:input.extent];
	CGImageRef cg = [[CIContext contextWithOptions:nil] createCGImage:output fromRect:input.extent];
	if (!cg) return image;
	UIImage *result = [UIImage imageWithCGImage:cg scale:image.scale orientation:image.imageOrientation];
	CGImageRelease(cg);
	return result;
}

static UIImage *decodedImage(NSData *data) {
	UIImage *image = data ? [UIImage imageWithData:data] : nil;
	if (!image) return nil;
	if (@available(iOS 15.0, *)) return [image imageByPreparingForDisplay] ?: image;
	return image;
}

@implementation NeonImage

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
}

+ (NSCache *)neonCache {
	static NSCache *cache;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
	return cache;
}

- (void)neonShow {
	UIImage *image = self.neonRaw;
	if (image && self.neonBlur > 0) image = blurredImage(image, self.neonBlur);
	if (image && self.neonRepeat) image = [image resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeTile];
	self.image = image;
}

- (void)setNeonRawImage:(UIImage *)image {
	self.neonRaw = image;
	[self neonShow];
}

- (void)neonLoad:(NSString *)uri {
	if ([uri isEqualToString:self.neonUri ?: @""]) return;
	self.neonUri = uri;
	[self setNeonRawImage:nil];
	if (uri.length == 0) return;
	UIImage *cached = [NeonImage.neonCache objectForKey:uri];
	if (cached) {
		[self setNeonRawImage:cached];
		dispatch_async(dispatch_get_main_queue(), ^{
			if ([self.neonUri isEqualToString:uri]) emitControl((int)self.tag, 5, @"", (float)cached.size.width, (float)cached.size.height);
		});
		return;
	}
	NSURL *url = [NSURL URLWithString:uri];
	if (!url) { emitControl((int)self.tag, 6, @"malformed URI", 0, 0); return; }
	__weak NeonImage *weakSelf = self;
	imagesInFlight += 1;
	[[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		UIImage *image = decodedImage(data);
		NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 200;
		NSString *failure = error ? error.localizedDescription : (status < 200 || status >= 300) ? [NSString stringWithFormat:@"HTTP %ld", (long)status] : image ? nil : @"cannot decode image";
		dispatch_async(dispatch_get_main_queue(), ^{
			imagesInFlight -= 1;
			NeonImage *view = weakSelf;
			if (!view || ![view.neonUri isEqualToString:uri]) return;
			if (failure) { emitControl((int)view.tag, 6, failure, 0, 0); return; }
			[NeonImage.neonCache setObject:image forKey:uri];
			[view setNeonRawImage:image];
			emitControl((int)view.tag, 5, @"", (float)image.size.width, (float)image.size.height);
		});
	}] resume];
}
@end

// Image.getSize / Image.prefetch (app.m "image.size"): load through the views' cache.
void niImageFetch(NSString *uri, void (^done)(UIImage *image, NSString *error)) {
	UIImage *cached = [NeonImage.neonCache objectForKey:uri];
	if (cached) { dispatch_async(dispatch_get_main_queue(), ^{ done(cached, nil); }); return; }
	NSURL *url = [NSURL URLWithString:uri];
	if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ done(nil, @"malformed URI"); }); return; }
	[[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		UIImage *image = decodedImage(data);
		NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 200;
		NSString *failure = error ? error.localizedDescription : (status < 200 || status >= 300) ? [NSString stringWithFormat:@"HTTP %ld", (long)status] : image ? nil : @"cannot decode image";
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!failure) [NeonImage.neonCache setObject:image forKey:uri];
			done(failure ? nil : image, failure);
		});
	}] resume];
}

static NSString *neonText(const char *text) { return [NSString stringWithUTF8String:text ? text : ""]; }

UIColor *neonCssColor(const char *css, UIColor *fallback) {
	if (!css || css[0] != '#') return fallback;
	char hex[7];
	size_t n = strlen(css + 1);
	if (n == 3) {
		for (int i = 0; i < 3; i++) hex[2 * i] = hex[2 * i + 1] = css[1 + i];
	} else if (n == 6) memcpy(hex, css + 1, 6);
	else return fallback;
	hex[6] = '\0';
	char *end = NULL;
	unsigned long rgb = strtoul(hex, &end, 16);
	if (end != hex + 6) return fallback;
	return [UIColor colorWithRed:((rgb >> 16) & 0xff) / 255.0 green:((rgb >> 8) & 0xff) / 255.0 blue:(rgb & 0xff) / 255.0 alpha:1];
}

// RN RCTNSWritingDirectionFromWritingDirection (RCTTextPrimitivesConversions.h:30, react-native 693e9628e8c):
// auto is Natural, and a value it does not know is Natural too (conversions.h:630).
static NSWritingDirection neonWritingDirection(const char *value) {
	if (strcmp(value, "ltr") == 0) return NSWritingDirectionLeftToRight;
	if (strcmp(value, "rtl") == 0) return NSWritingDirectionRightToLeft;
	return NSWritingDirectionNatural;
}

// RN RCTAttributedTextUtils.mm:207 sets paragraphStyle.baseWritingDirection on the text's paragraph style.
static void setParagraphDirection(NSMutableDictionary<NSAttributedStringKey, id> *attributes, NSWritingDirection direction) {
	NSMutableParagraphStyle *paragraph = [attributes[NSParagraphStyleAttributeName] mutableCopy] ?: [[NSMutableParagraphStyle alloc] init];
	paragraph.baseWritingDirection = direction;
	attributes[NSParagraphStyleAttributeName] = paragraph;
}

static void setTextDirection(NSMutableAttributedString *text, NSWritingDirection direction) {
	[text enumerateAttribute:NSParagraphStyleAttributeName inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(id style, NSRange range, BOOL *stop) {
		NSMutableDictionary<NSAttributedStringKey, id> *attributes = [NSMutableDictionary dictionary];
		if (style) attributes[NSParagraphStyleAttributeName] = style;
		setParagraphDirection(attributes, direction);
		[text addAttribute:NSParagraphStyleAttributeName value:attributes[NSParagraphStyleAttributeName] range:range];
	}];
}

// textSpans: records split by 0x1e, fields by 0x1f: text, colour, size, bold, italic,
// underline, line-through, press tag.
static void setLabelSpans(NeonLabel *label, const char *text) {
	label.neonSpansText = [NSString stringWithUTF8String:text];
	NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
	NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
	NSMutableArray<NSNumber *> *tags = [NSMutableArray array];
	NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
	paragraph.alignment = label.textAlignment;
	paragraph.baseWritingDirection = label.neonWritingDirection;
	for (NSString *record in [neonText(text) componentsSeparatedByString:@"\x1e"]) {
		NSArray<NSString *> *f = [record componentsSeparatedByString:@"\x1f"];
		if (f.count < 8) continue;
		CGFloat size = f[2].doubleValue > 0 ? f[2].doubleValue : 17;
		UIFont *font = neonFont(fontFamilyOf(label), size, [f[3] isEqualToString:@"1"], [f[4] isEqualToString:@"1"]);
		NSMutableDictionary<NSAttributedStringKey, id> *attributes = [NSMutableDictionary dictionary];
		attributes[NSFontAttributeName] = font;
		attributes[NSParagraphStyleAttributeName] = paragraph;
		attributes[NSForegroundColorAttributeName] = neonCssColor(f[1].UTF8String, label.textColor);
		if ([f[5] isEqualToString:@"1"]) attributes[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
		if ([f[6] isEqualToString:@"1"]) attributes[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
		NSRange range = NSMakeRange(out.length, f[0].length);
		[out appendAttributedString:[[NSAttributedString alloc] initWithString:f[0] attributes:attributes]];
		if (f[7].intValue != 0) {
			[ranges addObject:[NSValue valueWithRange:range]];
			[tags addObject:@(f[7].intValue)];
		}
	}
	label.attributedText = out;
	label.neonSpanRanges = ranges;
	label.neonSpanTags = tags;
}

static UIAccessibilityTraits roleTraits(const char *role) {
	if (strcmp(role, "button") == 0) return UIAccessibilityTraitButton;
	if (strcmp(role, "link") == 0) return UIAccessibilityTraitLink;
	if (strcmp(role, "header") == 0 || strcmp(role, "heading") == 0) return UIAccessibilityTraitHeader;
	if (strcmp(role, "image") == 0 || strcmp(role, "img") == 0) return UIAccessibilityTraitImage;
	if (strcmp(role, "imagebutton") == 0) return UIAccessibilityTraitImage | UIAccessibilityTraitButton;
	if (strcmp(role, "key") == 0 || strcmp(role, "keyboardkey") == 0) return UIAccessibilityTraitKeyboardKey;
	if (strcmp(role, "search") == 0) return UIAccessibilityTraitSearchField;
	if (strcmp(role, "adjustable") == 0) return UIAccessibilityTraitAdjustable;
	if (strcmp(role, "text") == 0 || strcmp(role, "summary") == 0) return UIAccessibilityTraitStaticText;
	if (strcmp(role, "progressbar") == 0) return UIAccessibilityTraitUpdatesFrequently;
	if (strcmp(role, "checkbox") == 0 || strcmp(role, "radio") == 0 || strcmp(role, "tab") == 0 || strcmp(role, "togglebutton") == 0 ||
		strcmp(role, "combobox") == 0 || strcmp(role, "menuitem") == 0) return UIAccessibilityTraitButton;
	return UIAccessibilityTraitNone;
}

static char kNeonRoleTraits;
static char kNeonStateTraits;
static char kNeonGroup;
static char kNeonRoleProp;
static char kNeonAccessibilityRole;
static char kNeonStateValue;
static char kNeonValueProp;
static char kNeonActions;
// RN UIView+React.m nativeID: the id is stored on the view and nothing reads it for accessibility.
static char kNeonNativeID;

static BOOL groupRole(const char *role) {
	return strcmp(role, "tablist") == 0 || strcmp(role, "radiogroup") == 0 || strcmp(role, "menu") == 0 || strcmp(role, "alert") == 0;
}

static BOOL isGroup(UIView *v) { return [objc_getAssociatedObject(v, &kNeonGroup) boolValue]; }

static void applyTraits(UIView *v) {
	NSNumber *role = objc_getAssociatedObject(v, &kNeonRoleTraits);
	NSNumber *state = objc_getAssociatedObject(v, &kNeonStateTraits);
	v.accessibilityTraits = (UIAccessibilityTraits)(role.unsignedLongLongValue | state.unsignedLongLongValue);
}

// RN RCTViewManager.m:222-258: role wins over accessibilityRole.
static void applyRole(UIView *v) {
	NSString *role = objc_getAssociatedObject(v, &kNeonRoleProp);
	if (role.length == 0) role = objc_getAssociatedObject(v, &kNeonAccessibilityRole);
	const char *text = role ? role.UTF8String : "";
	objc_setAssociatedObject(v, &kNeonRoleTraits, @(roleTraits(text)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	applyTraits(v);
	BOOL group = groupRole(text);
	objc_setAssociatedObject(v, &kNeonGroup, @(group), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	if (group) {
		v.accessibilityContainerType = UIAccessibilityContainerTypeSemanticGroup;
		if ([v isKindOfClass:NeonTouchView.class] && !((NeonTouchView *)v).neonAccessibleSet) v.isAccessibilityElement = NO;
	}
}

// RN RCTView.m:288-397: the state words and the accessibilityValue text (else now as a percentage
// of the range) join with ", ".
static void refreshAccessibilityValue(UIView *v) {
	NSString *state = objc_getAssociatedObject(v, &kNeonStateValue);
	NSString *value = objc_getAssociatedObject(v, &kNeonValueProp);
	NSMutableArray<NSString *> *parts = [NSMutableArray array];
	if (state) [parts addObject:state];
	if (value) [parts addObject:value];
	v.accessibilityValue = parts.count ? [parts componentsJoinedByString:@", "] : nil;
}

// text is "min,max,now,text"; the text field is last and may hold commas.
static void setAccessibilityValue(UIView *v, const char *text) {
	NSString *value = nil;
	NSString *rest = neonText(text);
	NSMutableArray<NSString *> *fields = [NSMutableArray array];
	for (int i = 0; i < 3; i++) {
		NSRange comma = [rest rangeOfString:@","];
		if (comma.location == NSNotFound) break;
		[fields addObject:[rest substringToIndex:comma.location]];
		rest = [rest substringFromIndex:comma.location + 1];
	}
	if (fields.count == 3) {
		if (rest.length > 0) value = rest;
		else if (fields[0].length && fields[1].length && fields[2].length) {
			int min = fields[0].intValue, max = fields[1].intValue, now = fields[2].intValue;
			if (min < max && min <= now && now <= max) value = [NSString stringWithFormat:@"%d percent", (now * 100) / (max - min)];
		}
	}
	objc_setAssociatedObject(v, &kNeonValueProp, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	refreshAccessibilityValue(v);
}

// RN RCTView.m:249-286: only a labelled action is a VoiceOver custom action; the label maps back
// to the action name that reaches onAccessibilityAction.
static BOOL performNeonAccessibilityAction(UIView *view, NSString *name) {
	NSDictionary<NSString *, NSString *> *actions = objc_getAssociatedObject(view, &kNeonActions);
	if (!actions[name]) return NO;
	neonEmitControl((int)view.tag, 15, name, 0, 0);
	return YES;
}

static void setAccessibilityActions(UIView *v, const char *text) {
	NSMutableDictionary<NSString *, NSString *> *byName = [NSMutableDictionary dictionary];
	NSMutableArray<UIAccessibilityCustomAction *> *custom = [NSMutableArray array];
	__weak UIView *weak = v;
	for (NSString *line in text[0] ? [neonText(text) componentsSeparatedByString:@"\n"] : @[]) {
		NSArray<NSString *> *fields = [line componentsSeparatedByString:@"\t"];
		NSString *name = fields[0];
		if (name.length == 0) continue;
		NSString *label = fields.count > 1 ? fields[1] : @"";
		byName[name] = label;
		if (label.length == 0) continue;
		[custom addObject:[[UIAccessibilityCustomAction alloc] initWithName:label actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
			UIView *view = weak;
			return view ? performNeonAccessibilityAction(view, name) : NO;
		}]];
	}
	objc_setAssociatedObject(v, &kNeonActions, byName.count ? byName : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	v.accessibilityCustomActions = custom.count ? custom : nil;
}

static BOOL hasToken(NSArray<NSString *> *tokens, NSString *token) { return [tokens containsObject:token]; }

static void setAccessibilityState(UIView *v, const char *text) {
	NSArray<NSString *> *tokens = text[0] ? [neonText(text) componentsSeparatedByString:@","] : @[];
	UIAccessibilityTraits traits = UIAccessibilityTraitNone;
	if (hasToken(tokens, @"selected")) traits |= UIAccessibilityTraitSelected;
	if (hasToken(tokens, @"disabled")) traits |= UIAccessibilityTraitNotEnabled;
	objc_setAssociatedObject(v, &kNeonStateTraits, @(traits), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	NSString *word = hasToken(tokens, @"checked") ? @"checked" : hasToken(tokens, @"unchecked") ? @"unchecked" :
		hasToken(tokens, @"mixed") ? @"mixed" : hasToken(tokens, @"expanded") ? @"expanded" : hasToken(tokens, @"collapsed") ? @"collapsed" : nil;
	objc_setAssociatedObject(v, &kNeonStateValue, word, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	refreshAccessibilityValue(v);
	applyTraits(v);
}

static UIKeyboardType keyboardType(const char *value) {
	if (strcmp(value, "numeric") == 0 || strcmp(value, "number-pad") == 0) return UIKeyboardTypeNumberPad;
	if (strcmp(value, "decimal-pad") == 0) return UIKeyboardTypeDecimalPad;
	if (strcmp(value, "phone-pad") == 0) return UIKeyboardTypePhonePad;
	if (strcmp(value, "email-address") == 0) return UIKeyboardTypeEmailAddress;
	if (strcmp(value, "url") == 0) return UIKeyboardTypeURL;
	return UIKeyboardTypeDefault;
}

static UIReturnKeyType returnKeyType(const char *value) {
	if (strcmp(value, "go") == 0) return UIReturnKeyGo;
	if (strcmp(value, "next") == 0) return UIReturnKeyNext;
	if (strcmp(value, "search") == 0) return UIReturnKeySearch;
	if (strcmp(value, "send") == 0) return UIReturnKeySend;
	return UIReturnKeyDone;
}

static void setInputProp(NeonInput *input, const char *name, const char *value) {
	BOOL yes = strcmp(value, "true") == 0;
	BOOL defaultYes = value[0] == '\0' || yes;
	NSString *text = [NSString stringWithUTF8String:value];
	if (strcmp(name, "value") == 0) {
		if (![input.text isEqualToString:text]) { input.neonWriting = YES; input.text = text; input.neonWriting = NO; }
	} else if (strcmp(name, "defaultValue") == 0) {
		if (input.text.length == 0) input.text = text;
	} else if (strcmp(name, "placeholder") == 0) input.placeholder = text;
	else if (strcmp(name, "placeholderTextColor") == 0) {
		input.attributedPlaceholder = [[NSAttributedString alloc] initWithString:input.placeholder ?: @"" attributes:@{ NSForegroundColorAttributeName: neonCssColor(value, UIColor.placeholderTextColor) }];
	} else if (strcmp(name, "editable") == 0) input.enabled = defaultYes;
	else if (strcmp(name, "secureTextEntry") == 0) input.secureTextEntry = yes;
	else if (strcmp(name, "keyboardType") == 0) input.keyboardType = keyboardType(value);
	else if (strcmp(name, "returnKeyType") == 0) input.returnKeyType = returnKeyType(value);
	else if (strcmp(name, "inputAccessoryViewID") == 0) setInputAccessoryID(input, value);
	else if (strcmp(name, "autoCorrect") == 0) input.autocorrectionType = value[0] == '\0' ? UITextAutocorrectionTypeDefault : yes ? UITextAutocorrectionTypeYes : UITextAutocorrectionTypeNo;
	else if (strcmp(name, "autoCapitalize") == 0) {
		input.autocapitalizationType = strcmp(value, "none") == 0 ? UITextAutocapitalizationTypeNone :
			strcmp(value, "words") == 0 ? UITextAutocapitalizationTypeWords :
			strcmp(value, "characters") == 0 ? UITextAutocapitalizationTypeAllCharacters : UITextAutocapitalizationTypeSentences;
	} else if (strcmp(name, "blurOnSubmit") == 0) input.neonBlurOnSubmit = defaultYes;
	else if (strcmp(name, "autoFocus") == 0) {
		input.neonAutoFocus = yes;
		if (yes && input.window) [input becomeFirstResponder];
	} else if (strcmp(name, "textInsets") == 0) {
		float left = 0, top = 0, right = 0, bottom = 0;
		if (sscanf(value, "%f,%f,%f,%f", &left, &top, &right, &bottom) == 4) {
			input.neonInsets = UIEdgeInsetsMake(top, left, bottom, right);
			[input setNeedsLayout];
		}
	} else if (strcmp(name, "maxLength") == 0) input.neonMaxLength = value[0] == '\0' ? -1 : atoi(value);
	else if (strcmp(name, "selection") == 0) [input neonSelect:value];
}

// RN's multiline TextInput (RCTMultilineTextInputView): a UITextView with a
// placeholder label, the same control phases as the single-line field.
@interface NeonTextArea : UITextView <UITextViewDelegate>
@property (nonatomic) BOOL neonWriting;
@property (nonatomic) BOOL neonBlurOnSubmit;
@property (nonatomic) NSInteger neonMaxLength;
@property (nonatomic, strong) UILabel *neonPlaceholder;
@end

@implementation NeonTextArea

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
}

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame textContainer:nil];
	if (self) {
		self.delegate = self;
		self.neonMaxLength = -1;
		self.backgroundColor = [UIColor clearColor];
		self.textColor = [UIColor whiteColor];
		self.font = [UIFont systemFontOfSize:17];
		self.textContainer.lineFragmentPadding = 0;
		self.textContainerInset = UIEdgeInsetsZero;
		_neonPlaceholder = [[UILabel alloc] initWithFrame:CGRectZero];
		_neonPlaceholder.textColor = UIColor.placeholderTextColor;
		_neonPlaceholder.numberOfLines = 0;
		[self addSubview:_neonPlaceholder];
	}
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	UIEdgeInsets inset = self.textContainerInset;
	CGFloat width = MAX(0, self.bounds.size.width - inset.left - inset.right);
	CGSize fit = [self.neonPlaceholder sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
	self.neonPlaceholder.frame = CGRectMake(inset.left, inset.top, width, fit.height);
	self.neonPlaceholder.font = self.font;
	self.neonPlaceholder.hidden = self.text.length > 0;
}

- (void)neonSetText:(NSString *)text {
	if ([self.text isEqualToString:text]) return;
	self.neonWriting = YES;
	self.text = text;
	self.neonWriting = NO;
	[self setNeedsLayout];
}

- (void)textViewDidChange:(UITextView *)view {
	[self setNeedsLayout];
	if (!self.neonWriting) emitControl((int)self.tag, 0, self.text, 0, 0);
}

- (void)textViewDidChangeSelection:(UITextView *)view {
	if (self.neonWriting) return;
	NSRange range = view.selectedRange;
	emitControl((int)self.tag, 9, [NSString stringWithFormat:@"%lu,%lu", (unsigned long)range.location, (unsigned long)(range.location + range.length)], 0, 0);
}

- (void)textViewDidBeginEditing:(UITextView *)view { emitControl((int)self.tag, 1, self.text, 0, 0); }
- (void)textViewDidEndEditing:(UITextView *)view { emitControl((int)self.tag, 2, self.text, 0, 0); }

- (BOOL)textView:(UITextView *)view shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
	if (self.neonBlurOnSubmit && [text isEqualToString:@"\n"]) {
		emitControl((int)self.tag, 3, self.text, 0, 0);
		[self resignFirstResponder];
		return NO;
	}
	if (self.neonMaxLength < 0) return YES;
	return (NSInteger)(view.text.length - range.length + text.length) <= self.neonMaxLength;
}

@end

static void setTextAreaProp(NeonTextArea *area, const char *name, const char *value) {
	BOOL yes = strcmp(value, "true") == 0;
	BOOL defaultYes = value[0] == '\0' || yes;
	NSString *text = [NSString stringWithUTF8String:value];
	if (strcmp(name, "value") == 0) [area neonSetText:text];
	else if (strcmp(name, "defaultValue") == 0) { if (area.text.length == 0) [area neonSetText:text]; }
	else if (strcmp(name, "placeholder") == 0) { area.neonPlaceholder.text = text; [area setNeedsLayout]; }
	else if (strcmp(name, "placeholderTextColor") == 0) area.neonPlaceholder.textColor = neonCssColor(value, UIColor.placeholderTextColor);
	else if (strcmp(name, "editable") == 0) area.editable = defaultYes;
	else if (strcmp(name, "secureTextEntry") == 0) area.secureTextEntry = yes;
	else if (strcmp(name, "keyboardType") == 0) area.keyboardType = keyboardType(value);
	else if (strcmp(name, "returnKeyType") == 0) area.returnKeyType = value[0] ? returnKeyType(value) : UIReturnKeyDefault;
	else if (strcmp(name, "inputAccessoryViewID") == 0) setInputAccessoryID(area, value);
	else if (strcmp(name, "autoCorrect") == 0) area.autocorrectionType = value[0] == '\0' ? UITextAutocorrectionTypeDefault : yes ? UITextAutocorrectionTypeYes : UITextAutocorrectionTypeNo;
	else if (strcmp(name, "autoCapitalize") == 0) {
		area.autocapitalizationType = strcmp(value, "none") == 0 ? UITextAutocapitalizationTypeNone :
			strcmp(value, "words") == 0 ? UITextAutocapitalizationTypeWords :
			strcmp(value, "characters") == 0 ? UITextAutocapitalizationTypeAllCharacters : UITextAutocapitalizationTypeSentences;
	} else if (strcmp(name, "blurOnSubmit") == 0) area.neonBlurOnSubmit = yes;
	else if (strcmp(name, "autoFocus") == 0) { if (yes) dispatch_async(dispatch_get_main_queue(), ^{ [area becomeFirstResponder]; }); }
	else if (strcmp(name, "textInsets") == 0) {
		float left = 0, top = 0, right = 0, bottom = 0;
		if (sscanf(value, "%f,%f,%f,%f", &left, &top, &right, &bottom) == 4) {
			area.textContainerInset = UIEdgeInsetsMake(top, left, bottom, right);
			[area setNeedsLayout];
		}
	} else if (strcmp(name, "maxLength") == 0) area.neonMaxLength = value[0] == '\0' ? -1 : atoi(value);
	else if (strcmp(name, "selection") == 0) {
		long start = 0, end = 0;
		if (sscanf(value, "%ld,%ld", &start, &end) == 2) {
			NSUInteger length = area.text.length;
			NSUInteger from = MIN((NSUInteger)MAX(0, start), length);
			NSUInteger to = MIN((NSUInteger)MAX((long)from, end), length);
			area.neonWriting = YES;
			area.selectedRange = NSMakeRange(from, to - from);
			area.neonWriting = NO;
		}
	}
}

static UIView *focusedInput(UIView *view) {
	if (view.isFirstResponder && ([view isKindOfClass:UITextField.class] || [view isKindOfClass:UITextView.class])) return view;
	for (UIView *child in view.subviews) {
		UIView *focused = focusedInput(child);
		if (focused) return focused;
	}
	return nil;
}

@interface NeonScrollView : UIScrollView <UIScrollViewDelegate, UIGestureRecognizerDelegate>
@property (nonatomic) NSInteger neonPersistTaps;
@property (nonatomic, strong) UITapGestureRecognizer *neonKeyboardTap;
@property (nonatomic) BOOL neonRefreshingDesired;
@property (nonatomic, strong) UIColor *neonRefreshTint;
@property (nonatomic, copy) NSString *neonRefreshTitle;
- (void)neonSetContentSize:(CGSize)size;
- (void)neonEmit:(int)phase;
- (void)neonSetRefreshing:(BOOL)refreshing;
- (void)neonRefresh:(UIRefreshControl *)control;
@end

@implementation NeonScrollView {
	BOOL _isUserTriggeredScrolling;
	BOOL _isSetContentOffsetDisabled;
	BOOL _keyboardVisible;
	BOOL _refreshingProgrammatically;
}

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.delegate = self;
		self.delaysContentTouches = NO;
		self.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
		self.alwaysBounceVertical = YES;
		_neonKeyboardTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(neonDismissKeyboard:)];
		_neonKeyboardTap.delegate = self;
		[self addGestureRecognizer:_neonKeyboardTap];
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(neonKeyboardFrame:) name:UIKeyboardWillChangeFrameNotification object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(neonKeyboardHidden:) name:UIKeyboardWillHideNotification object:nil];
	}
	return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)neonKeyboardFrame:(NSNotification *)notification {
	CGRect frame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
	CGRect screen = self.window ? self.window.screen.bounds : UIScreen.mainScreen.bounds;
	_keyboardVisible = CGRectIntersectsRect(screen, frame) && CGRectGetHeight(CGRectIntersection(screen, frame)) > 0;
}
- (void)neonKeyboardHidden:(NSNotification *)notification { _keyboardVisible = NO; }

- (void)layoutSubviews {
	[super layoutSubviews];
	if (_neonRefreshingDesired && !_refreshingProgrammatically && self.window && self.refreshControl && !self.refreshControl.isRefreshing) {
		_refreshingProgrammatically = YES;
		[self.refreshControl sizeToFit];
		CGFloat height = self.refreshControl.bounds.size.height;
		[self setContentOffset:CGPointMake(self.contentOffset.x, self.contentOffset.y - height) animated:NO];
		[self.refreshControl beginRefreshing];
	}
}

- (void)neonSetRefreshing:(BOOL)refreshing {
	self.neonRefreshingDesired = refreshing;
	if (refreshing) { [self setNeedsLayout]; return; }
	if (_refreshingProgrammatically && self.contentOffset.y < -self.contentInset.top) {
		[self setContentOffset:CGPointMake(self.contentOffset.x, -self.contentInset.top) animated:NO];
	}
	_refreshingProgrammatically = NO;
	[self.refreshControl endRefreshing];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
	if (recognizer != _neonKeyboardTap) return YES;
	if (_neonPersistTaps == 1 || !_keyboardVisible || !focusedInput(self.window)) return NO;
	BOOL handled = NO;
	for (UIView *target = touch.view; target && target != self; target = target.superview) {
		if ([target isKindOfClass:UITextField.class] || [target isKindOfClass:UITextView.class]) return NO;
		if ([target isKindOfClass:UIControl.class] || ([target isKindOfClass:NeonTouchView.class] && ((NeonTouchView *)target).neonHandlesPress)) handled = YES;
	}
	return _neonPersistTaps == 0 || !handled;
}

// RN RCTScrollViewComponentView touchesShouldCancelInContentView: the scroll view takes a drag
// that starts on a UIControl too (UIKit's default keeps it), unless a blocking responder inside
// holds the touch. The pan recognizer begins before the content view sees this move, so report it first.
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
	UIView *tagged = view;
	while (tagged && tagged != self && !([tagged isKindOfClass:NeonTouchView.class] && tagged.tag != 0)) tagged = tagged.superview;
	if (tagged && tagged != self) {
		CGPoint at = [self.panGestureRecognizer locationInView:nil];
		g_lastTag = (int)tagged.tag;
		g_lastPhase = 4;
		g_touchX = (float)at.x;
		g_touchY = (float)at.y;
		g_touchTime = g_touchTime + 0.5;
		call0(s_touch);
	}
	UIView *holder = g_responderView;
	return !(holder && [holder isDescendantOfView:self]);
}

- (void)neonDismissKeyboard:(UITapGestureRecognizer *)recognizer {
	if (recognizer.state == UIGestureRecognizerStateEnded) [self.window endEditing:YES];
}

// RN Fabric preserves the actual user offset during content-size and frame writes.
- (void)setContentOffset:(CGPoint)contentOffset {
	if (!_isSetContentOffsetDisabled) [super setContentOffset:contentOffset];
}

- (void)setFrame:(CGRect)frame {
	BOOL previous = _isSetContentOffsetDisabled;
	_isSetContentOffsetDisabled = _isUserTriggeredScrolling;
	[super setFrame:frame];
	_isSetContentOffsetDisabled = previous;
}

- (void)neonSetContentSize:(CGSize)size {
	if (CGSizeEqualToSize(self.contentSize, size)) return;
	BOOL previous = _isSetContentOffsetDisabled;
	_isSetContentOffsetDisabled = _isUserTriggeredScrolling;
	self.contentSize = size;
	_isSetContentOffsetDisabled = previous;
}

- (void)neonEmit:(int)phase {
	if (self.tag == 0) return;
	g_scrollTag = (int)self.tag;
	g_scrollPhase = phase;
	g_scrollX = (float)self.contentOffset.x;
	g_scrollY = (float)self.contentOffset.y;
	g_scrollW = (float)self.bounds.size.width;
	g_scrollH = (float)self.bounds.size.height;
	g_scrollContentW = (float)self.contentSize.width;
	g_scrollContentH = (float)self.contentSize.height;
	call0(s_scroll);
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
	_isUserTriggeredScrolling = YES;
	[self neonEmit:1];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
	[self neonEmit:2];
	if (decelerate) [self neonEmit:3];
	else _isUserTriggeredScrolling = NO;
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
	_isUserTriggeredScrolling = NO;
	[self neonEmit:4];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
	[self neonEmit:4];
}

- (BOOL)scrollViewShouldScrollToTop:(UIScrollView *)scrollView {
	_isUserTriggeredScrolling = YES;
	return YES;
}

- (void)scrollViewDidScrollToTop:(UIScrollView *)scrollView {
	_isUserTriggeredScrolling = NO;
}

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
	if (!self.window) _isUserTriggeredScrolling = NO;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView { [self neonEmit:0]; }
- (void)neonRefresh:(UIRefreshControl *)control {
	[self neonEmit:5];
	if (!self.neonRefreshingDesired) [control endRefreshing];
}
@end

@interface NeonVC : UIViewController
@end

static NeonVC *g_vc = nil;
static UIStatusBarStyle g_statusBarStyle = UIStatusBarStyleDefault;
static BOOL g_statusBarHidden = NO;

// RN StatusBar on iOS: bar style and visibility through the view controller;
// iOS has no status bar background and RN's translucent is Android-only, so both do nothing here.
// The container fills the window, as RN's iOS root does; SafeAreaView pads by niSafeAreaInset.
static CGRect containerFrame(UIView *root) {
	return root.bounds;
}

static void setStatusBar(const char *name, const char *value) {
	if (strcmp(name, "statusBarTranslucent") == 0) return;
	if (strcmp(name, "statusBarStyle") == 0) {
		g_statusBarStyle = strcmp(value, "light-content") == 0 ? UIStatusBarStyleLightContent :
			strcmp(value, "dark-content") == 0 ? UIStatusBarStyleDarkContent : UIStatusBarStyleDefault;
	} else if (strcmp(name, "statusBarHidden") == 0) g_statusBarHidden = strcmp(value, "true") == 0;
	else return;
	[g_vc setNeedsStatusBarAppearanceUpdate];
}

@implementation NeonVC

- (UIStatusBarStyle)preferredStatusBarStyle { return g_statusBarStyle; }
- (BOOL)prefersStatusBarHidden { return g_statusBarHidden; }

- (void)viewDidLoad {
	[super viewDidLoad];
	g_vc = self;
	g_dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 1 : 0;
	if (@available(iOS 17.0, *)) {
		[self registerForTraitChanges:@[UITraitUserInterfaceStyle.class] withHandler:^(__kindof id<UITraitEnvironment> env, UITraitCollection *previous) {
			publishEnvironment(g_keyboardH, env.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 1 : 0);
		}];
	}
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(neonKeyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(neonKeyboardHide:) name:UIKeyboardWillHideNotification object:nil];
	self.view.backgroundColor = [UIColor blackColor];
	g_container = [[UIView alloc] initWithFrame:containerFrame(self.view)];
	g_container.userInteractionEnabled = YES;
	[g_container addGestureRecognizer:[[NeonRootTouchHandler alloc] init]];
	[self.view addSubview:g_container];
	call0(s_mount);
}

- (void)neonKeyboard:(NSNotification *)notification {
	CGRect frame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
	CGRect screen = self.view.window ? self.view.window.screen.bounds : UIScreen.mainScreen.bounds;
	CGFloat height = CGRectGetHeight(CGRectIntersection(screen, frame));
	CGFloat bottomInset = self.view.safeAreaInsets.bottom;
	publishEnvironment((float)MAX(0, height - bottomInset), g_dark);
}

- (void)neonKeyboardHide:(NSNotification *)notification { publishEnvironment(0, g_dark); }

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
	[super traitCollectionDidChange:previous];
	publishEnvironment(g_keyboardH, self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 1 : 0);
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	static CGRect lastSafe;
	CGRect frame = containerFrame(self.view);
	CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
	if (CGRectEqualToRect(g_container.frame, frame) && CGRectEqualToRect(lastSafe, safe)) return;
	g_container.frame = frame;
	lastSafe = safe;
	call0(s_resize);
}

@end

@interface NeonAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static void neonCheckViewClasses(void);

@implementation NeonAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	niLinkingLaunched(launchOptions);
#ifndef NDEBUG
	neonCheckViewClasses();
#endif
	self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
	self.window.rootViewController = [[NeonVC alloc] init];
	[self.window makeKeyAndVisible];
	return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application { niLinkingActive(); }

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
	niLinkingOpened(url);
	return YES;
}

- (BOOL)application:(UIApplication *)application continueUserActivity:(NSUserActivity *)userActivity restorationHandler:(void (^)(NSArray<id<UIUserActivityRestoring>> *))restorationHandler {
	if ([userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb] && userActivity.webpageURL != nil) niLinkingOpened(userActivity.webpageURL);
	return YES;
}

- (void)applicationWillTerminate:(UIApplication *)application { call0(s_teardown); }
@end

void niRegisterApp(msClosure mount) {
	s_mount = mount;
}

void niSetResizeHandler(msClosure handler) {
	s_resize = handler;
}

int niRunApp(void) {
	loopStart();
	@autoreleasepool {
		return UIApplicationMain(0, nil, nil, NSStringFromClass([NeonAppDelegate class]));
	}
}

void *niContainerView(void) {
	return (__bridge void *)g_container;
}

float niScreenWidth(void) {
	return (float)g_container.bounds.size.width;
}

float niScreenHeight(void) {
	return (float)g_container.bounds.size.height;
}

float niSafeAreaInset(int edge) {
	if (!g_vc || !g_container) return 0;
	CGRect safe = g_vc.view.safeAreaLayoutGuide.layoutFrame;
	CGRect c = g_container.frame;
	CGFloat inset = edge == 0 ? CGRectGetMinY(safe) - CGRectGetMinY(c)
		: edge == 1 ? CGRectGetMaxX(c) - CGRectGetMaxX(safe)
		: edge == 2 ? CGRectGetMaxY(c) - CGRectGetMaxY(safe)
		: CGRectGetMinX(safe) - CGRectGetMinX(c);
	return (float)MAX(0, inset);
}

// --- views ---

void *niViewCreate(void) {
	return CFBridgingRetain([[NeonTouchView alloc] initWithFrame:CGRectZero]);
}

void *niTextCreate(void) {
	NeonLabel *label = [[NeonLabel alloc] initWithFrame:CGRectZero];
	label.textColor = [UIColor whiteColor];
	label.font = [UIFont systemFontOfSize:17];
	label.backgroundColor = [UIColor clearColor];
	label.numberOfLines = 0;
	return CFBridgingRetain(label);
}

void niAddChild(void *parent, void *child) {
	UIView *p = (__bridge UIView *)parent;
	UIView *c = (__bridge UIView *)child;
	[p addSubview:c];
}

void niBringChildToFront(void *child) {
	UIView *c = (__bridge UIView *)child;
	[c.superview bringSubviewToFront:c];
}

void niViewSetTag(void *view, int32_t tag) {
	UIView *v = (__bridge UIView *)view;
	v.tag = tag;
}

void *niInputCreate(void) {
	return CFBridgingRetain([[NeonInput alloc] initWithFrame:CGRectZero]);
}

void *niImageCreate(void) {
	NeonImage *image = [[NeonImage alloc] initWithFrame:CGRectZero];
	image.contentMode = UIViewContentModeScaleAspectFill;
	image.clipsToBounds = YES;
	return CFBridgingRetain(image);
}

void *niTextAreaCreate(void) {
	return CFBridgingRetain([[NeonTextArea alloc] initWithFrame:CGRectZero]);
}

void niControlSetTag(void *control, int32_t tag) {
	UIView *v = (__bridge UIView *)control;
	v.tag = tag;
}

void niSetProp(void *view, const char *name, const char *value) {
	UIView *v = (__bridge UIView *)view;
	const char *text = value ? value : "";
	if (strncmp(name, "statusBar", 9) == 0) { setStatusBar(name, text); return; }
	if (strcmp(name, "accessibilityLabel") == 0) {
		v.accessibilityLabel = text[0] ? [NSString stringWithUTF8String:text] : nil;
		if ([v isKindOfClass:NeonTouchView.class] && !((NeonTouchView *)v).neonAccessibleSet && !isGroup(v)) v.isAccessibilityElement = text[0] != '\0';
	}
	else if (strcmp(name, "accessibilityHint") == 0) v.accessibilityHint = text[0] ? [NSString stringWithUTF8String:text] : nil;
	else if (strcmp(name, "accessible") == 0) {
		v.isAccessibilityElement = strcmp(text, "true") == 0;
		if ([v isKindOfClass:NeonTouchView.class]) ((NeonTouchView *)v).neonAccessibleSet = text[0] != '\0';
	}
	else if (strcmp(name, "accessibilityRole") == 0 || strcmp(name, "role") == 0) {
		objc_setAssociatedObject(v, strcmp(name, "role") == 0 ? &kNeonRoleProp : &kNeonAccessibilityRole, [NSString stringWithUTF8String:text], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		applyRole(v);
	}
	else if (strcmp(name, "accessibilityValue") == 0) setAccessibilityValue(v, text);
	else if (strcmp(name, "accessibilityElementsHidden") == 0) v.accessibilityElementsHidden = strcmp(text, "true") == 0;
	else if (strcmp(name, "accessibilityViewIsModal") == 0) v.accessibilityViewIsModal = strcmp(text, "true") == 0;
	else if (strcmp(name, "accessibilityActions") == 0) setAccessibilityActions(v, text);
	else if (strcmp(name, "accessibilityLiveRegion") == 0 || strcmp(name, "importantForAccessibility") == 0 ||
		strcmp(name, "accessibilityLabelledBy") == 0 || strcmp(name, "focusable") == 0) {}
	else if (strcmp(name, "accessibilityState") == 0) setAccessibilityState(v, text);
	else if (strcmp(name, "nativeID") == 0) {
		objc_setAssociatedObject(v, &kNeonNativeID, text[0] ? [NSString stringWithUTF8String:text] : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		if ([v conformsToProtocol:@protocol(NeonComponentView)]) [(id<NeonComponentView>)v neonSetProp:name value:text];
	}
	else if (strcmp(name, "overflow") == 0) v.clipsToBounds = strcmp(text, "hidden") == 0;
	else if (strcmp(name, "hitSlop") == 0) {
		float top = 0, left = 0, bottom = 0, right = 0;
		if ([v isKindOfClass:NeonTouchView.class] && sscanf(text, "%f,%f,%f,%f", &top, &left, &bottom, &right) == 4) {
			((NeonTouchView *)v).neonHitSlop = UIEdgeInsetsMake(top, left, bottom, right);
		}
	}
	else if (strcmp(name, "androidRipple") == 0) {}
	else if (strcmp(name, "writingDirection") == 0) {
		NSWritingDirection direction = neonWritingDirection(text);
		if ([v isKindOfClass:NeonLabel.class]) {
			NeonLabel *label = (NeonLabel *)v;
			label.neonWritingDirection = direction;
			NSMutableAttributedString *spans = [label.attributedText mutableCopy];
			if (spans.length) { setTextDirection(spans, direction); label.attributedText = spans; }
		}
		else if ([v isKindOfClass:UITextField.class]) {
			NSMutableDictionary<NSAttributedStringKey, id> *attributes = [((UITextField *)v).defaultTextAttributes mutableCopy];
			setParagraphDirection(attributes, direction);
			((UITextField *)v).defaultTextAttributes = attributes;
		} else if ([v isKindOfClass:UITextView.class]) {
			UITextView *area = (UITextView *)v;
			NSMutableDictionary<NSAttributedStringKey, id> *attributes = [area.typingAttributes mutableCopy];
			setParagraphDirection(attributes, direction);
			area.typingAttributes = attributes;
			if (area.textStorage.length) setTextDirection(area.textStorage, direction);
		}
	}
	else if (strcmp(name, "fontFamily") == 0 && [v respondsToSelector:@selector(setFont:)]) {
		NSString *family = [NSString stringWithUTF8String:text];
		objc_setAssociatedObject(v, &kNeonFontFamily, family, OBJC_ASSOCIATION_COPY_NONATOMIC);
		UIFont *current = [(id)v font];
		BOOL bold = (current.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold) != 0;
		[(id)v setFont:neonFont(family, current.pointSize > 0 ? current.pointSize : 17, bold, NO)];
		if ([v isKindOfClass:NeonTextArea.class]) ((NeonTextArea *)v).neonPlaceholder.font = ((NeonTextArea *)v).font;
		if ([v isKindOfClass:NeonLabel.class] && ((NeonLabel *)v).neonSpansText.length) setLabelSpans((NeonLabel *)v, ((NeonLabel *)v).neonSpansText.UTF8String);
	}
	else if (strcmp(name, "textAlign") == 0 && [v respondsToSelector:@selector(setTextAlignment:)]) {
		NSTextAlignment alignment = strcmp(text, "left") == 0 ? NSTextAlignmentLeft :
			strcmp(text, "center") == 0 ? NSTextAlignmentCenter :
			strcmp(text, "right") == 0 ? NSTextAlignmentRight :
			strcmp(text, "justify") == 0 ? NSTextAlignmentJustified : NSTextAlignmentNatural;
		[(id)v setTextAlignment:alignment];
	}
	else if ([v conformsToProtocol:@protocol(NeonComponentView)]) [(id<NeonComponentView>)v neonSetProp:name value:text];
	else if ([v isKindOfClass:UILabel.class]) {
		UILabel *label = (UILabel *)v;
		if (strcmp(name, "textSpans") == 0 && [v isKindOfClass:NeonLabel.class]) setLabelSpans((NeonLabel *)v, text);
		else if (strcmp(name, "numberOfLines") == 0) label.numberOfLines = text[0] ? atoi(text) : 0;
		else if (strcmp(name, "ellipsizeMode") == 0) {
			label.lineBreakMode = strcmp(text, "head") == 0 ? NSLineBreakByTruncatingHead :
				strcmp(text, "middle") == 0 ? NSLineBreakByTruncatingMiddle :
				strcmp(text, "clip") == 0 ? NSLineBreakByClipping : NSLineBreakByTruncatingTail;
		}
	}
	else if ([v isKindOfClass:NeonInput.class]) setInputProp((NeonInput *)v, name, text);
	else if ([v isKindOfClass:NeonTextArea.class]) setTextAreaProp((NeonTextArea *)v, name, text);
	else if ([v isKindOfClass:NeonImage.class]) {
		NeonImage *image = (NeonImage *)v;
		if (strcmp(name, "source") == 0) [image neonLoad:[NSString stringWithUTF8String:text]];
		else if (strcmp(name, "resizeMode") == 0) {
			image.contentMode = strcmp(text, "contain") == 0 ? UIViewContentModeScaleAspectFit :
				strcmp(text, "stretch") == 0 || strcmp(text, "repeat") == 0 ? UIViewContentModeScaleToFill :
				strcmp(text, "center") == 0 ? UIViewContentModeCenter : UIViewContentModeScaleAspectFill;
			image.neonRepeat = strcmp(text, "repeat") == 0;
			[image neonShow];
		} else if (strcmp(name, "blurRadius") == 0) {
			image.neonBlur = (CGFloat)atof(text);
			[image neonShow];
		}
	}
}

void niSetFocused(void *control, int focused) {
	UIView *v = (__bridge UIView *)control;
	if (focused) [v becomeFirstResponder];
	else [v resignFirstResponder];
}

void niAccessibilityFocus(void *view) {
	UIView *v = (__bridge UIView *)view;
	dispatch_async(dispatch_get_main_queue(), ^{
		UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, v);
	});
}

void niSetControlHandler(msClosure handler) { s_control = handler; }
int niLastControlTag(void) { return g_controlTag; }
int niLastControlPhase(void) { return g_controlPhase; }
const char *niLastControlValue(void) { return g_controlValue ? g_controlValue : ""; }
float niLastControlWidth(void) { return g_controlW; }
float niLastControlHeight(void) { return g_controlH; }
void niSetEnvironmentHandler(msClosure handler) { s_environment = handler; }
float niKeyboardHeight(void) { return g_keyboardH; }
int niColorScheme(void) { return g_dark; }

void niViewSetPressable(void *view) {
	UIView *v = (__bridge UIView *)view;
	if ([v isKindOfClass:NeonLabel.class]) v.userInteractionEnabled = YES;
	if (![v isKindOfClass:NeonTouchView.class]) return;
	NeonTouchView *touch = (NeonTouchView *)v;
	touch.neonHandlesPress = YES;
}
void niRemoveFromParent(void *child) {
	UIView *c = (__bridge UIView *)child;
	[c removeFromSuperview];
}

void niViewRelease(void *view) {
	if (view) {
		UIView *v = (__bridge UIView *)view;
		if ([v isKindOfClass:NeonScrollView.class]) { ((NeonScrollView *)v).delegate = nil; v.tag = 0; }
		if ([v respondsToSelector:@selector(neonRelease)]) [(id<NeonComponentView>)v neonRelease];
		CFRelease((CFTypeRef)view);
	}
}

void niSetFrame(void *view, float x, float y, float w, float h) {
	UIView *v = (__bridge UIView *)view;
	// Set bounds and centre: UIKit leaves frame undefined under non-identity transforms.
	// Preserve bounds.origin; UIScrollView stores its contentOffset there.
	CGRect bounds = v.bounds;
	bounds.size = CGSizeMake(w, h);
	v.bounds = bounds;
	v.center = CGPointMake(x + w * 0.5f, y + h * 0.5f);
}

static const void *kNeonAccessoryIDKey = &kNeonAccessoryIDKey;
void (*neonApplyInputAccessory)(UIView *input);

NSHashTable<UIView *> *neonAccessoryInputs(void) {
	static NSHashTable *table;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
	return table;
}

NSString *neonInputAccessoryID(UIView *input) { return objc_getAssociatedObject(input, kNeonAccessoryIDKey); }

static void setInputAccessoryID(UIView *input, const char *value) {
	NSString *key = value[0] ? [NSString stringWithUTF8String:value] : nil;
	objc_setAssociatedObject(input, kNeonAccessoryIDKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
	if (key) [neonAccessoryInputs() addObject:input];
	else [neonAccessoryInputs() removeObject:input];
	if (neonApplyInputAccessory) neonApplyInputAccessory(input);
}

static const void *kNeonRotationKey = &kNeonRotationKey;
static const void *kNeonAffineKey = &kNeonAffineKey;

static CGAffineTransform neonAffine(CGFloat sx, CGFloat sy, CGFloat tx, CGFloat ty, CGFloat degrees) {
	CGAffineTransform t = CGAffineTransformMakeTranslation(tx, ty);
	t = CGAffineTransformRotate(t, degrees * M_PI / 180.0);
	return CGAffineTransformScale(t, sx, sy);
}

static double neonTransformPart(UIView *v, int index) {
	NSArray<NSNumber *> *affine = objc_getAssociatedObject(v, kNeonAffineKey);
	NSNumber *rotation = objc_getAssociatedObject(v, kNeonRotationKey);
	if (index == 4) return rotation ? rotation.doubleValue : 0;
	if (affine) return affine[index].doubleValue;
	return index < 2 ? 1 : 0;
}

static void neonApplyTransform(UIView *v) {
	v.transform = neonAffine(neonTransformPart(v, 0), neonTransformPart(v, 1), neonTransformPart(v, 2),
		neonTransformPart(v, 3), neonTransformPart(v, 4));
}

void niSetTransform(void *view, float scaleX, float scaleY, float translateX, float translateY) {
	UIView *v = (__bridge UIView *)view;
	objc_setAssociatedObject(v, kNeonAffineKey, @[@(scaleX), @(scaleY), @(translateX), @(translateY)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	neonApplyTransform(v);
}

void niSetRotation(void *view, float degrees) {
	UIView *v = (__bridge UIView *)view;
	objc_setAssociatedObject(v, kNeonRotationKey, @(degrees), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	neonApplyTransform(v);
}

void *niScrollCreate(void) {
	return CFBridgingRetain([[NeonScrollView alloc] initWithFrame:CGRectZero]);
}

void niScrollSetTag(void *scroll, int32_t tag) {
	UIScrollView *s = (__bridge UIScrollView *)scroll;
	s.tag = tag;
}

void niScrollSetContentSize(void *scroll, float w, float h) {
	NeonScrollView *s = (__bridge NeonScrollView *)scroll;
	[s neonSetContentSize:CGSizeMake(w, h)];
}

void niScrollSetOption(void *scroll, const char *name, const char *value) {
	NeonScrollView *s = (__bridge NeonScrollView *)scroll;
	BOOL yes = strcmp(value, "true") == 0;
	BOOL defaultYes = value[0] == '\0' || yes;
	if (strcmp(name, "horizontal") == 0) {
		s.alwaysBounceHorizontal = yes;
		s.alwaysBounceVertical = !yes;
	} else if (strcmp(name, "scrollEnabled") == 0) s.scrollEnabled = defaultYes;
	else if (strcmp(name, "showsHorizontalScrollIndicator") == 0) s.showsHorizontalScrollIndicator = defaultYes;
	else if (strcmp(name, "showsVerticalScrollIndicator") == 0) s.showsVerticalScrollIndicator = defaultYes;
	else if (strcmp(name, "pagingEnabled") == 0) s.pagingEnabled = yes;
	else if (strcmp(name, "keyboardDismissMode") == 0) {
		s.keyboardDismissMode = strcmp(value, "interactive") == 0 ? UIScrollViewKeyboardDismissModeInteractive :
			strcmp(value, "on-drag") == 0 ? UIScrollViewKeyboardDismissModeOnDrag : UIScrollViewKeyboardDismissModeNone;
	} else if (strcmp(name, "keyboardShouldPersistTaps") == 0) {
		s.neonPersistTaps = strcmp(value, "always") == 0 ? 1 : strcmp(value, "handled") == 0 ? 2 : 0;
	} else if (strcmp(name, "refreshTintColor") == 0) {
		s.neonRefreshTint = value[0] ? neonCssColor(value, nil) : nil;
		s.refreshControl.tintColor = s.neonRefreshTint;
	} else if (strcmp(name, "refreshTitle") == 0) {
		s.neonRefreshTitle = value[0] ? [NSString stringWithUTF8String:value] : nil;
		s.refreshControl.attributedTitle = s.neonRefreshTitle ? [[NSAttributedString alloc] initWithString:s.neonRefreshTitle] : nil;
	} else if (strcmp(name, "refreshEnabled") == 0) {
		if (yes && !s.refreshControl) {
			UIRefreshControl *control = [[UIRefreshControl alloc] init];
			[control addTarget:s action:@selector(neonRefresh:) forControlEvents:UIControlEventValueChanged];
			control.tintColor = s.neonRefreshTint;
			if (s.neonRefreshTitle) control.attributedTitle = [[NSAttributedString alloc] initWithString:s.neonRefreshTitle];
			s.refreshControl = control;
		} else if (!yes) s.refreshControl = nil;
	} else if (strcmp(name, "refreshing") == 0) {
		if (!s.refreshControl && yes) {
			s.refreshControl = [[UIRefreshControl alloc] init];
			[s.refreshControl addTarget:s action:@selector(neonRefresh:) forControlEvents:UIControlEventValueChanged];
		}
		[s neonSetRefreshing:yes];
	}
}

void niScrollTo(void *scroll, float x, float y, int animated) {
	NeonScrollView *s = (__bridge NeonScrollView *)scroll;
	CGFloat maxX = MAX(0, s.contentSize.width - s.bounds.size.width);
	CGFloat maxY = MAX(0, s.contentSize.height - s.bounds.size.height);
	CGPoint to = CGPointMake(MIN(MAX(0, x), maxX), MIN(MAX(0, y), maxY));
	if (animated && !CGPointEqualToPoint(s.contentOffset, to)) [s neonEmit:3];
	[s setContentOffset:to animated:animated != 0];
}

void niScrollShift(void *scroll, float dx, float dy) {
	NeonScrollView *s = (__bridge NeonScrollView *)scroll;
	s.contentOffset = CGPointMake(s.contentOffset.x + dx, s.contentOffset.y + dy);
}

float niScrollOffsetX(void *scroll) {
	return (float)((__bridge UIScrollView *)scroll).contentOffset.x;
}

float niScrollOffsetY(void *scroll) {
	return (float)((__bridge UIScrollView *)scroll).contentOffset.y;
}

void niSetBackgroundColor(void *view, float r, float g, float b, float a) {
	UIView *v = (__bridge UIView *)view;
	v.backgroundColor = [UIColor colorWithRed:r green:g blue:b alpha:a];
}

void niSetCornerRadius(void *view, float radius) {
	UIView *v = (__bridge UIView *)view;
	v.layer.cornerRadius = radius;
	v.layer.masksToBounds = radius > 0;
}

void niSetOpacity(void *view, float opacity) {
	UIView *v = (__bridge UIView *)view;
	v.alpha = opacity;
}

// --- layerMotion.h: a track handed to Core Animation, which the render server runs off the main thread ---

static NSString *layerKey(int32_t property) {
	if (property == 0) return @"neon.opacity";
	if (property == 1) return @"neon.transform";
	char message[96];
	snprintf(message, sizeof message, "layer property %d is neither opacity (0) nor transform (1)", property);
	fail(message);
	return nil;
}

static int64_t layerWidth(int32_t property) {
	(void)layerKey(property);
	return property == 0 ? 1 : 5;
}

void niLayerWrite(void *view, int32_t property, const double *values, int64_t count) {
	if (count != layerWidth(property)) fail("niLayerWrite: the value count does not match the property");
	UIView *v = (__bridge UIView *)view;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	if (property == 0) {
		v.layer.opacity = (float)values[0];
	} else {
		objc_setAssociatedObject(v, kNeonAffineKey, @[@(values[0]), @(values[1]), @(values[2]), @(values[3])],
			OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		objc_setAssociatedObject(v, kNeonRotationKey, @(values[4]), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		neonApplyTransform(v);
	}
	[CATransaction commit];
}

// Under niLayerHold an animation is installed as a copy held at its local time, as Exact holds a managed
// animation (SvgScene.swift:81-99): speed 0, timeOffset the local time, beginTime 0. The record keeps the live one.
@interface NeonHeldLayerTrack : NSObject
@property(nonatomic, strong) CAKeyframeAnimation *animation;
@property(nonatomic, weak) CALayer *layer;
@property(nonatomic, copy) NSString *key;
@property(nonatomic) double motionBegin, heldOffset;
@end

@implementation NeonHeldLayerTrack
@end

static double g_heldMs = NAN;
static NSMutableArray<NeonHeldLayerTrack *> *g_heldTracks;
static char kNeonLayerTracksKey;

static BOOL layerTrackHeld(NeonHeldLayerTrack *track) { return !isnan(track.heldOffset); }

static CAKeyframeAnimation *heldLayerAnimation(NeonHeldLayerTrack *track) {
	if (!layerTrackHeld(track)) return track.animation;
	CAKeyframeAnimation *held = [track.animation copy];
	held.speed = 0;
	held.timeOffset = track.heldOffset;
	held.beginTime = 0;
	return held;
}

static NSMutableDictionary<NSString *, NeonHeldLayerTrack *> *layerTracksOf(UIView *v, BOOL create) {
	NSMutableDictionary *tracks = objc_getAssociatedObject(v, &kNeonLayerTracksKey);
	if (!tracks && create) {
		tracks = [NSMutableDictionary dictionary];
		objc_setAssociatedObject(v, &kNeonLayerTracksKey, tracks, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	}
	return tracks;
}

static CFTimeInterval layerTrackEnd(CAKeyframeAnimation *animation) {
	float repeats = animation.repeatCount > 0 ? animation.repeatCount : 1;
	double active = animation.duration * repeats * (animation.autoreverses ? 2 : 1);
	return animation.beginTime + active / animation.speed;
}

// UIKit drops a layer's animations when its view leaves the window (observed on the simulator, 2026-12-02); re-add them
// on return from the record niLayerAnimate keeps, as macOS does (macos/bridge.m rehandLayerTracks) and as Exact
// re-applies a view's retained animation specs when it reappears (SvgScene.swift:674-678).
void neonRehandLayerTracks(UIView *v) {
	NSMutableDictionary<NSString *, NeonHeldLayerTrack *> *tracks = layerTracksOf(v, NO);
	if (!tracks.count || !v.window) return;
	CALayer *layer = v.layer;
	CFTimeInterval now = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
	for (NSString *key in tracks.allKeys) {
		NeonHeldLayerTrack *track = tracks[key];
		if (!layerTrackHeld(track) && now >= layerTrackEnd(track.animation)) {
			[tracks removeObjectForKey:key];
			continue;
		}
		if (![layer animationForKey:key]) [layer addAnimation:heldLayerAnimation(track) forKey:key];
	}
}

// A view class that can be handed a track without its own didMoveToWindow loses the track when its view leaves the window:
// at launch every class the host creates, the bridge's own and each NeonComponentView, must get that method from a Neon
// class (its own override or a Neon superclass's), not from UIKit's; that the override calls neonRehandLayerTracks is not checked.
static BOOL classDefinesDidMoveToWindow(Class cls) {
	unsigned int count = 0;
	Method *methods = class_copyMethodList(cls, &count);
	BOOL found = NO;
	for (unsigned int i = 0; i < count && !found; i++) found = method_getName(methods[i]) == @selector(didMoveToWindow);
	free(methods);
	return found;
}

static void neonCheckViewClasses(void) {
	NSMutableArray<Class> *classes = [@[NeonTouchView.class, NeonLabel.class, NeonInput.class, NeonImage.class, NeonTextArea.class, NeonScrollView.class] mutableCopy];
	unsigned int count = 0;
	Class *all = objc_copyClassList(&count);
	for (unsigned int i = 0; i < count; i++) {
		if (class_conformsToProtocol(all[i], @protocol(NeonComponentView)) && [all[i] isSubclassOfClass:UIView.class]) [classes addObject:all[i]];
	}
	free(all);
	for (Class cls in classes) {
		Class definer = cls;
		while (definer && !classDefinesDidMoveToWindow(definer)) definer = class_getSuperclass(definer);
		if (!definer || strncmp(class_getName(definer), "Neon", 4) != 0) {
			char message[160];
			snprintf(message, sizeof message, "%s does not override didMoveToWindow to call neonRehandLayerTracks", class_getName(cls));
			fail(message);
		}
	}
}

static double heldOffsetAt(NeonHeldLayerTrack *track, double heldMs) {
	CAKeyframeAnimation *a = track.animation;
	return niLayerHeldOffset(heldMs, track.motionBegin, a.speed, a.duration, a.repeatCount, a.autoreverses);
}

static void forgetHeldTrack(CALayer *layer, NSString *key) {
	for (NeonHeldLayerTrack *track in [g_heldTracks copy]) {
		if (track.layer == layer && [track.key isEqualToString:key]) [g_heldTracks removeObject:track];
	}
}

void niLayerHold(double timeMs) {
	g_heldMs = timeMs;
	if (!g_heldTracks) g_heldTracks = [NSMutableArray array];
	if (isnan(timeMs)) {
		[g_heldTracks removeAllObjects];
		return;
	}
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for (NeonHeldLayerTrack *track in [g_heldTracks copy]) {
		if (!track.layer) {
			[g_heldTracks removeObject:track];
			continue;
		}
		double offset = heldOffsetAt(track, timeMs);
		if (offset == track.heldOffset) continue;
		track.heldOffset = offset;
		[track.layer addAnimation:heldLayerAnimation(track) forKey:track.key];
	}
	[CATransaction commit];
}

void niLayerAnimate(void *view, int32_t property, const double *keyTimes, int64_t keyCount,
	const double *values, int64_t valueCount, double durationMs, double repeatCount,
	int32_t autoreverses, double startMs, double offsetMs, double speed, double lagMs) {
	int64_t width = layerWidth(property);
	if (keyCount < 2 || valueCount != keyCount * width) fail("niLayerAnimate: keys and values do not match");
	if (!(durationMs > 0) || !(speed > 0)) fail("niLayerAnimate: duration and speed must be positive");
	CALayer *layer = ((__bridge UIView *)view).layer;
	NSMutableArray<NSNumber *> *times = [NSMutableArray arrayWithCapacity:(NSUInteger)keyCount];
	NSMutableArray *frames = [NSMutableArray arrayWithCapacity:(NSUInteger)keyCount];
	for (int64_t i = 0; i < keyCount; i++) {
		[times addObject:@(keyTimes[i])];
		const double *at = values + i * width;
		if (property == 0) {
			[frames addObject:@(at[0])];
		} else {
			CGAffineTransform t = neonAffine(at[0], at[1], at[2], at[3], at[4]);
			[frames addObject:[NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(t)]];
		}
	}
	CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:property == 0 ? @"opacity" : @"transform"];
	animation.keyTimes = times;
	animation.values = frames;
	animation.calculationMode = kCAAnimationLinear;
	animation.duration = durationMs / 1000.0;
	animation.repeatCount = (float)repeatCount;
	animation.autoreverses = autoreverses != 0;
	animation.speed = (float)speed;
	BOOL held = !isnan(g_heldMs);
	double begin, timeOffset, repeats;
	niLayerPlan(held ? g_heldMs / 1000.0 : [layer convertTime:CACurrentMediaTime() fromLayer:nil], startMs, offsetMs, speed, lagMs,
		animation.duration, repeatCount, animation.autoreverses, held, &begin, &timeOffset, &repeats);
	animation.beginTime = begin;
	animation.timeOffset = timeOffset;
	animation.repeatCount = (float)repeats;
	animation.fillMode = kCAFillModeBackwards;
	animation.removedOnCompletion = YES;
	forgetHeldTrack(layer, layerKey(property));
	NeonHeldLayerTrack *track = [NeonHeldLayerTrack new];
	track.animation = animation;
	track.layer = layer;
	track.key = layerKey(property);
	track.motionBegin = held ? animation.beginTime : NAN;
	track.heldOffset = held ? heldOffsetAt(track, g_heldMs) : NAN;
	[layer addAnimation:heldLayerAnimation(track) forKey:track.key];
	layerTracksOf((__bridge UIView *)view, YES)[track.key] = track;
	if (held) [g_heldTracks addObject:track];
}

void niLayerRemove(void *view, int32_t property) {
	CALayer *layer = ((__bridge UIView *)view).layer;
	forgetHeldTrack(layer, layerKey(property));
	[layerTracksOf((__bridge UIView *)view, NO) removeObjectForKey:layerKey(property)];
	[layer removeAnimationForKey:layerKey(property)];
}

double niLayerPresented(void *view, int32_t component) {
	CALayer *layer = ((__bridge UIView *)view).layer;
	CALayer *shown = layer.presentationLayer ?: layer;
	if (component == 0) return shown.opacity;
	CATransform3D t = shown.transform;
	double scaleX = hypot(t.m11, t.m12);
	switch (component) {
	case 1: return scaleX;
	case 2: return scaleX > 0 ? (t.m11 * t.m22 - t.m12 * t.m21) / scaleX : 0;
	case 3: return t.m41;
	case 4: return t.m42;
	case 5: return atan2(t.m12, t.m11) * 180.0 / M_PI;
	}
	fail("niLayerPresented: layer component out of range");
	return 0;
}

// --- text ---

void niSetText(void *label, const char *s) {
	UILabel *l = (__bridge UILabel *)label;
	l.text = [NSString stringWithUTF8String:s ? s : ""];
	if ([l isKindOfClass:NeonLabel.class]) {
		((NeonLabel *)l).neonSpanRanges = @[];
		((NeonLabel *)l).neonSpanTags = @[];
	}
}

void niSetTextColor(void *label, float r, float g, float b, float a) {
	UILabel *l = (__bridge UILabel *)label;
	l.textColor = [UIColor colorWithRed:r green:g blue:b alpha:a];
}

void niSetFont(void *label, float size, int bold) {
	UILabel *l = (__bridge UILabel *)label;
	l.font = neonFont(fontFamilyOf(l), size, bold, NO);
}

void niMeasureText(void *label, float maxWidth) {
	UILabel *l = (__bridge UILabel *)label;
	CGSize fit = [l sizeThatFits:CGSizeMake(maxWidth, CGFLOAT_MAX)];
	g_measuredW = (float)ceil(fit.width);
	g_measuredH = (float)ceil(fit.height);
}

float niMeasuredW(void) { return g_measuredW; }
float niMeasuredH(void) { return g_measuredH; }

static CGRect g_measurement;
int32_t niMeasureInWindow(void *view) {
	g_measurement = CGRectZero;
	UIView *v = (__bridge UIView *)view;
	if (!v.window) return -1;
	if (v.hidden) return 0;
	g_measurement = [v convertRect:v.bounds toView:v.window];
	return 1;
}
double niMeasurementX(void) { return g_measurement.origin.x; }
double niMeasurementY(void) { return g_measurement.origin.y; }
double niMeasurementW(void) { return g_measurement.size.width; }
double niMeasurementH(void) { return g_measurement.size.height; }

// --- events ---

void niSetTouchHandler(msClosure handler) {
	s_touch = handler;
}

int niLastTouchTag(void) { return g_lastTag; }
int niLastTouchPhase(void) { return g_lastPhase; }
float niLastTouchX(void) { return g_touchX; }
float niLastTouchY(void) { return g_touchY; }
double niLastTouchTime(void) { return g_touchTime; }

void niSetResponder(void *view, int blockNativeResponder) {
	g_responderView = blockNativeResponder ? (__bridge UIView *)view : nil;
}

void niClearResponder(void) { g_responderView = nil; }

void niSetScrollHandler(msClosure handler) {
	s_scroll = handler;
}

int niLastScrollTag(void) { return g_scrollTag; }
int niLastScrollPhase(void) { return g_scrollPhase; }
float niLastScrollX(void) { return g_scrollX; }
float niLastScrollY(void) { return g_scrollY; }
float niLastScrollWidth(void) { return g_scrollW; }
float niLastScrollHeight(void) { return g_scrollH; }
float niLastScrollContentWidth(void) { return g_scrollContentW; }
float niLastScrollContentHeight(void) { return g_scrollContentH; }

void niSetTeardownHandler(msClosure handler) {
	s_teardown = handler;
}

void niSetLoopHandler(msClosure handler) {
	s_loop = handler;
}

void niInvokeClosure(msClosure c) { call0(c); }
static msClosure s_frame;

@interface NeonFrameTarget : NSObject
@end

extern double msTimeMonotonic(void);

static BOOL g_frameWanted = NO;
static int g_frameIdleTicks = 0;
static double g_frameTime = 0;

// Pausing the link after every frame loses frames (makepad's LINK_IDLE), so it runs a few idle ticks first.
enum { FRAME_IDLE_TICKS_BEFORE_PAUSE = 4 };

@implementation NeonFrameTarget
- (void)tick:(CADisplayLink *)link {
	if (!g_frameWanted) {
		g_frameIdleTicks += 1;
		if (g_frameIdleTicks >= FRAME_IDLE_TICKS_BEFORE_PAUSE) link.paused = YES;
		return;
	}
	g_frameWanted = NO;
	g_frameIdleTicks = 0;
	g_frameTime = msTimeMonotonic() + (link.targetTimestamp - CACurrentMediaTime()) * 1000.0;
	call0(s_frame);
}
@end

static CADisplayLink *g_frameLink;
static NeonFrameTarget *g_frameTarget;

void niSetFrameHandler(msClosure handler) { s_frame = handler; }

double niFrameTime(void) { return g_frameTime; }

int niRequestFrame(void) {
	if (!g_frameLink) {
		g_frameTarget = [NeonFrameTarget new];
		g_frameLink = [CADisplayLink displayLinkWithTarget:g_frameTarget selector:@selector(tick:)];
		UIScreen *screen = g_container.window.screen ?: UIScreen.mainScreen;
		float fastest = (float)screen.maximumFramesPerSecond;
		g_frameLink.preferredFrameRateRange = CAFrameRateRangeMake(fastest, fastest, fastest);
		[g_frameLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
	}
	g_frameWanted = YES;
	g_frameIdleTicks = 0;
	g_frameLink.paused = NO;
	return 1;
}
