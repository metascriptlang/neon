#import <Cocoa/Cocoa.h>
#import "view.h"
#import "../apple/svg.h"
#include "../native/components.h"
#include <stdio.h>
#include <string.h>

@interface NeonSvgCanvas : NSView
@property (nonatomic, copy) NSArray<NSString *> *neonTokens;
@end

@implementation NeonSvgCanvas
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }

- (void)drawRect:(NSRect)rect {
	(void)rect;
	if (self.neonTokens.count) neonDrawSvg(NSGraphicsContext.currentContext.CGContext, self.bounds.size, self.neonTokens);
}
@end

@interface NeonSvgView : NeonView <NeonComponentView>
@property (nonatomic, strong) NeonSvgCanvas *canvas;
@end

@implementation NeonSvgView
- (instancetype)initWithFrame:(NSRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.clips = YES;
		_canvas = [[NeonSvgCanvas alloc] initWithFrame:NSZeroRect];
		[self addSubview:_canvas];
	}
	return self;
}

- (void)setFrameSize:(NSSize)size {
	[super setFrameSize:size];
	self.canvas.frame = NSMakeRect(0, 0, size.width, size.height);
	[self.canvas setNeedsDisplay:YES];
}

- (void)setProp:(const char *)name value:(const char *)value {
	if (!strcmp(name, "displayList")) {
		NSString *list = @(value);
		self.canvas.neonTokens = list.length ? [list componentsSeparatedByString:@" "] : @[];
		[self.canvas setNeedsDisplay:YES];
	} else {
		char what[128];
		snprintf(what, sizeof what, "Svg niSetProp(%s)", name);
		neonUnimplemented(what);
	}
}
@end

void *niSvgCreate(void) {
	neonRequireRoot("niSvgCreate");
	return (void *)CFBridgingRetain([[NeonSvgView alloc] initWithFrame:NSZeroRect]);
}
