#ifndef NEON_IOS_INPUT_H
#define NEON_IOS_INPUT_H

#import "component.h"

// The TextInputs of iOS, for the UIKit host (bridge.m) and the SwiftUI one (../swiftui/input.swift).
@interface NeonInput : UITextField <UITextFieldDelegate>
@property (nonatomic) BOOL neonWriting;
@property (nonatomic) BOOL neonBlurOnSubmit;
@property (nonatomic) BOOL neonAutoFocus;
@property (nonatomic) BOOL neonPasting;
@property (nonatomic) NSInteger neonMaxLength;
@property (nonatomic) UIEdgeInsets neonInsets;
@end

// RN's multiline TextInput (RCTMultilineTextInputView): a UITextView with a
// placeholder label, the same control phases as the single-line field.
@interface NeonTextArea : UITextView <UITextViewDelegate>
@property (nonatomic) BOOL neonWriting;
@property (nonatomic) BOOL neonBlurOnSubmit;
@property (nonatomic) BOOL neonAutoFocus;
@property (nonatomic) BOOL neonPasting;
@property (nonatomic) NSInteger neonMaxLength;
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
