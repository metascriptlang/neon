#include "glue.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if TARGET_OS_OSX
#import "../macos/view.h"
#import "../apple/roles.h"
#elif TARGET_OS_IOS
#import "../ios/component.h"
#endif

// What src/platform/macos and src/platform/ios give their component views, for the ones this host shows (foreign.swift).
void neonEmitControl(int32_t tag, int phase, NSString *value, float width, float height) {
	if (tag != 0) neonControl(tag, phase, value.UTF8String ?: "", width, height);
}

#if TARGET_OS_OSX
@implementation NeonView
- (instancetype)initWithFrame:(NSRect)frame {
	self = [super initWithFrame:frame];
	if (self) self.wantsLayer = YES;
	return self;
}
- (BOOL)isFlipped { return YES; }
- (void)setFrameSize:(NSSize)size {
	[super setFrameSize:size];
	self.w = size.width;
	self.h = size.height;
}
- (void)setClips:(BOOL)clips {
	_clips = clips;
	self.layer.masksToBounds = clips;
}
@end

NSString *neonSpokenRole(NSString *role, NSString *accessibilityRole) {
	NSString *mapped = role && ![role isEqualToString:@"rowgroup"] ? (ariaRole(role) ?: traitRole(role)) : nil;
	return mapped ?: accessibilityRole ? traitRole(accessibilityRole) : nil;
}
void neonRequireRoot(const char *what) { (void)what; }
void neonUnimplemented(const char *what) {
	fprintf(stderr, "neon swiftui host: %s is not written yet\n", what);
	abort();
}
void neonFail(const char *message) {
	fprintf(stderr, "neon swiftui host: %s\n", message);
	abort();
}
void neonRequestFrame(void) {}
void neonForeignTag(NSView *view, int32_t tag) { ((NeonView *)view).neonTag = tag; }
void neonForeignProp(NSView *view, const char *name, const char *value) { [(NSView<NeonComponentView> *)view setProp:name value:value]; }
void neonForeignRelease(NSView *view) { if ([view respondsToSelector:@selector(neonRelease)]) [(NSView<NeonComponentView> *)view neonRelease]; }
#elif TARGET_OS_IOS
@implementation NeonTouchView
@end
void neonAttachTouchHandler(UIView *view) { (void)view; }
void neonForeignTag(UIView *view, int32_t tag) { view.tag = tag; }
void neonForeignProp(UIView *view, const char *name, const char *value) { [(UIView<NeonComponentView> *)view neonSetProp:name value:value]; }
void neonForeignRelease(UIView *view) { if ([view respondsToSelector:@selector(neonRelease)]) [(UIView<NeonComponentView> *)view neonRelease]; }
#endif
