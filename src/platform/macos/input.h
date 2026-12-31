#ifndef NEON_MACOS_INPUT_H
#define NEON_MACOS_INPUT_H

#import "view.h"

// The TextInputs of macOS, for the AppKit host (bridge.m) and the SwiftUI one (../swiftui/input.swift).
@interface NeonInput : NeonView <NSTextViewDelegate>
@property(nonatomic) BOOL multiline, blurOnSubmit, upper, autoFocus, editable, composed;
@property(nonatomic) BOOL autoCorrect, defaultAutoCorrect;
@property(nonatomic) int writing;
@property(nonatomic) NSInteger maxLength;
@property(nonatomic) NSEdgeInsets insets;
@property(nonatomic, copy) NSString *family, *placeholder, *pendingSelection;
@property(nonatomic) CGFloat fontSize;
@property(nonatomic) BOOL bold;
@property(nonatomic, strong) NSColor *color, *placeholderColor;
@property(nonatomic) NSTextAlignment alignment;
@property(nonatomic) NSWritingDirection direction;
@property(nonatomic, strong) NSTextField *field;
@property(nonatomic, strong) NSScrollView *scroll;
@property(nonatomic, strong) NSTextView *textView;
- (instancetype)initMultiline:(BOOL)multiline;
- (NSString *)text;
- (NSView *)editingView;
- (void)applyStyle;
- (void)focus:(BOOL)focused;
- (NSSize)measure:(CGFloat)maxWidth;
- (void)setProp:(const char *)name value:(const char *)value;
@end

// The host's part: a control phase of ../native/bridge.h niSetControlHandler, and what takes the keys after a blur.
void neonInputEvent(NeonInput *input, int phase, NSString *value);
NSResponder *neonRestingResponder(NSView *view);
void neonRequestFrame(void);
NSFont *neonFont(NSString *family, CGFloat size, BOOL bold, BOOL italic);

NSTextAlignment neonTextAlignment(const char *value);
NSWritingDirection neonWritingDirection(const char *value);

#endif
