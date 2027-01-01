#import "gradient.h"
#include <math.h>

static NSString *const kHolder = @"neon.gradients";

CALayer *neonSetGradients(CALayer *layer, const char *paints) {
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for (CALayer *held in [layer.sublayers copy]) if ([held.name isEqualToString:kHolder]) [held removeFromSuperlayer];
	CALayer *holder = nil;
	const CGRect box = layer.bounds;
	const CGFloat w = box.size.width, h = box.size.height;
	if (paints[0] && w > 0 && h > 0) {
		holder = [CALayer layer];
		holder.name = kHolder;
		holder.frame = box;
		holder.zPosition = -1024; // as React Native's BACKGROUND_COLOR_ZPOSITION
		NSArray<NSString *> *word = [@(paints) componentsSeparatedByString:@" "];
		NSUInteger at = 0;
		while (at < word.count) {
			const BOOL linear = [word[at++] isEqualToString:@"l"];
			CGFloat m[6], c[5];
			for (int i = 0; i < 6; i++) m[i] = word[at++].doubleValue;
			for (int i = 0; i < (linear ? 4 : 5); i++) c[i] = word[at++].doubleValue;
			CAGradientLayer *shade = [CAGradientLayer layer];
			if (linear) {
				// The layer works its line out in a square that it then stretches to the box.
				const CGFloat dx = c[2] - c[0], dy = c[3] - c[1], line = dx * dx + dy * dy, p = w * dx / line, q = h * dy / line;
				shade.startPoint = CGPointMake(c[0] / w, c[1] / h);
				shade.endPoint = CGPointMake(c[0] / w + p / (p * p + q * q), c[1] / h + q / (p * p + q * q));
			} else {
				shade.type = kCAGradientLayerRadial;
				shade.startPoint = CGPointMake(m[4] / w, m[5] / h);
				shade.endPoint = CGPointMake((m[4] + m[0]) / w, (m[5] + m[3]) / h);
			}
			const NSInteger stops = word[at++].integerValue;
			NSMutableArray *colors = [NSMutableArray array], *places = [NSMutableArray array];
			for (NSInteger i = 0; i < stops; i++, at += 5) {
				[places addObject:@(word[at].doubleValue)];
				CGColorRef color = CGColorCreateSRGB(word[at + 1].doubleValue / 255, word[at + 2].doubleValue / 255, word[at + 3].doubleValue / 255, word[at + 4].doubleValue);
				[colors addObject:(__bridge_transfer id)color];
			}
			shade.colors = colors;
			shade.locations = places;
			shade.frame = CGRectMake(0, 0, w, h);
			[holder addSublayer:shade];
		}
		[layer insertSublayer:holder atIndex:0];
	}
	[CATransaction commit];
	return holder;
}
