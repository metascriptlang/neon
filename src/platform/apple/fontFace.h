#ifndef NEON_APPLE_FONT_FACE_H
#define NEON_APPLE_FONT_FACE_H

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>

// The registered face of the family nearest the weight and slant, or NULL for a family niRegisterFace never took.
CTFontRef neonDeclaredFont(NSString *family, CGFloat size, BOOL bold, BOOL italic) CF_RETURNS_RETAINED;

#endif
