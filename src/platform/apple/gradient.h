#ifndef NEON_APPLE_GRADIENT_H
#define NEON_APPLE_GRADIENT_H

#import <QuartzCore/QuartzCore.h>

// Shows the gradients of src/render/gradient.ms (gradientPaints) in the layer, over its background colour and under the rest
// of it, in place of the ones it had; returns the layer that holds them, or nil for none. The layer clips them.
CALayer *neonSetGradients(CALayer *layer, const char *paints);

#endif
