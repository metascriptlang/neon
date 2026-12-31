#ifndef NEON_APPLE_SVG_H
#define NEON_APPLE_SVG_H

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// Draws the display list of src/components/svg/scene.ms (encodeScene), split at its spaces. The context is the current one
// of UIKit or AppKit too, with y pointing down.
void neonDrawSvg(CGContextRef context, CGSize size, NSArray<NSString *> *list);

#endif
