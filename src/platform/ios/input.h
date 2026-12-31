#ifndef NEON_IOS_INPUT_H
#define NEON_IOS_INPUT_H

#import "component.h"

// The TextInputs of iOS, for the UIKit host (bridge.m) and the SwiftUI one (../swiftui/input.swift).
@protocol NeonComposing <UITextInput>
// The program's value for a text still being composed: written over the composition, both would stand side by side.
@property (nonatomic, copy) NSString *neonHeldValue;
@property (nonatomic) BOOL neonComposed;
@property (nonatomic) NSInteger neonMaxLength;
- (void)neonSetText:(NSString *)text;
@end

@interface NeonInput : UITextField <UITextFieldDelegate, NeonComposing>
@property (nonatomic) BOOL neonWriting;
@property (nonatomic) BOOL neonBlurOnSubmit;
@property (nonatomic) BOOL neonAutoFocus;
@property (nonatomic) BOOL neonPasting;
@property (nonatomic) UIEdgeInsets neonInsets;
@end

// RN's multiline TextInput (RCTMultilineTextInputView): a UITextView with a
// placeholder label, the same control phases as the single-line field.
@interface NeonTextArea : UITextView <UITextViewDelegate, NeonComposing>
@property (nonatomic) BOOL neonWriting;
@property (nonatomic) BOOL neonBlurOnSubmit;
@property (nonatomic) BOOL neonAutoFocus;
@property (nonatomic) BOOL neonPasting;
@property (nonatomic, strong) UILabel *neonPlaceholder;
@end

void neonInputProp(UIView *input, const char *name, const char *value);
void neonInputDirection(UIView *input, NSWritingDirection direction);
// The host's part: a control phase of ../native/bridge.h niSetControlHandler.
void neonInputEvent(UIView *input, int phase, NSString *value);

NSTextAlignment neonTextAlignment(const char *value);
NSWritingDirection neonWritingDirection(const char *value);
void neonSetTextDirection(NSMutableAttributedString *text, NSWritingDirection direction);

#endif
