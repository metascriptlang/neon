#import "component.h"
#import "../apple/svg.h"
#include "../native/components.h"
#include <string.h>

@interface NeonSvgView : UIView <NeonComponentView>
@property (nonatomic, copy) NSArray<NSString *> *neonTokens;
@end

@implementation NeonSvgView

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
}
- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = NO;
		self.backgroundColor = UIColor.clearColor;
		self.contentMode = UIViewContentModeRedraw;
		self.clipsToBounds = YES;
		self.userInteractionEnabled = NO;
		self.accessibilityTraits = UIAccessibilityTraitImage;
	}
	return self;
}
- (CGSize)sizeThatFits:(CGSize)size { (void)size; return CGSizeZero; }
- (BOOL)isAccessibilityElement { return self.accessibilityLabel.length > 0; }
- (void)neonSetList:(const char *)text {
	NSString *list = [NSString stringWithUTF8String:text];
	self.neonTokens = list.length ? [list componentsSeparatedByString:@" "] : @[];
	[self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
	(void)rect;
	if (self.neonTokens.count) neonDrawSvg(UIGraphicsGetCurrentContext(), self.bounds.size, self.neonTokens);
}

- (void)neonSetProp:(const char *)name value:(const char *)text {
	if (strcmp(name, "displayList") == 0) [self neonSetList:text];
}
@end

void *niSvgCreate(void) { return CFBridgingRetain([[NeonSvgView alloc] initWithFrame:CGRectZero]); }
