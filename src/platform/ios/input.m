#import "input.h"
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Under the SwiftUI host alone (../swiftui/input.m), so that the UIKit host stays as it was: key presses, a composition the
// program's value and maxLength wait for, and a padding counted once (UITextField takes the text rectangle for its own size and
// for the placeholder's place).
#ifndef NEON_SWIFTUI
#define NEON_SWIFTUI 0
#endif

// RN RCTNSWritingDirectionFromWritingDirection (RCTTextPrimitivesConversions.h:30, react-native 693e9628e8c):
// auto is Natural, and a value it does not know is Natural too (conversions.h:630).
NSWritingDirection neonWritingDirection(const char *value) {
	if (strcmp(value, "ltr") == 0) return NSWritingDirectionLeftToRight;
	if (strcmp(value, "rtl") == 0) return NSWritingDirectionRightToLeft;
	return NSWritingDirectionNatural;
}

// RN RCTAttributedTextUtils.mm:207 sets paragraphStyle.baseWritingDirection on the text's paragraph style.
static void setParagraphDirection(NSMutableDictionary<NSAttributedStringKey, id> *attributes, NSWritingDirection direction) {
	NSMutableParagraphStyle *paragraph = [attributes[NSParagraphStyleAttributeName] mutableCopy] ?: [[NSMutableParagraphStyle alloc] init];
	paragraph.baseWritingDirection = direction;
	attributes[NSParagraphStyleAttributeName] = paragraph;
}

void neonSetTextDirection(NSMutableAttributedString *text, NSWritingDirection direction) {
	[text enumerateAttribute:NSParagraphStyleAttributeName inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(id style, NSRange range, BOOL *stop) {
		NSMutableDictionary<NSAttributedStringKey, id> *attributes = [NSMutableDictionary dictionary];
		if (style) attributes[NSParagraphStyleAttributeName] = style;
		setParagraphDirection(attributes, direction);
		[text addAttribute:NSParagraphStyleAttributeName value:attributes[NSParagraphStyleAttributeName] range:range];
	}];
}

NSTextAlignment neonTextAlignment(const char *value) {
	return strcmp(value, "left") == 0 ? NSTextAlignmentLeft :
		strcmp(value, "center") == 0 ? NSTextAlignmentCenter :
		strcmp(value, "right") == 0 ? NSTextAlignmentRight :
		strcmp(value, "justify") == 0 ? NSTextAlignmentJustified : NSTextAlignmentNatural;
}

static const void *kNeonAccessoryIDKey = &kNeonAccessoryIDKey;
void (*neonApplyInputAccessory)(UIView *input);

NSHashTable<UIView *> *neonAccessoryInputs(void) {
	static NSHashTable *table;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
	return table;
}

NSString *neonInputAccessoryID(UIView *input) { return objc_getAssociatedObject(input, kNeonAccessoryIDKey); }

static void setInputAccessoryID(UIView *input, const char *value) {
	NSString *key = value[0] ? [NSString stringWithUTF8String:value] : nil;
	objc_setAssociatedObject(input, kNeonAccessoryIDKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
	if (key) [neonAccessoryInputs() addObject:input];
	else [neonAccessoryInputs() removeObject:input];
	if (neonApplyInputAccessory) neonApplyInputAccessory(input);
}

// RN RCTTextInputComponentView.mm:444 textInputShouldChangeText and TextInputEventEmitter.cpp:116: a pasted text is no key.
static void tellKey(UIView *input, NSString *text) {
	if (!NEON_SWIFTUI) return;
	neonInputEvent(input, 16, text.length == 0 ? @"Backspace" : [text isEqualToString:@"\n"] ? @"Enter" : [text isEqualToString:@"\t"] ? @"Tab" : text);
}

static NSString *cutTo(NSString *text, NSInteger most) {
	if (most <= 0) return @"";
	NSRange last = [text rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)most - 1];
	return [text substringToIndex:NSMaxRange(last) > (NSUInteger)most ? last.location : (NSUInteger)most];
}

static NSInteger caretOf(id<UITextInput> input) { return [input offsetFromPosition:input.beginningOfDocument toPosition:input.selectedTextRange.end]; }

static void showText(UIView<NeonComposing> *input, NSString *text, NSInteger caret) {
	[input neonSetText:text];
	UITextPosition *at = [input positionFromPosition:input.beginningOfDocument offset:MIN(caret, (NSInteger)text.length)];
	if (at) input.selectedTextRange = [input textRangeFromPosition:at toPosition:at];
}

static void reportText(UIView<NeonComposing> *input, NSString *now) {
	if (input.markedTextRange) {
		input.neonComposed = YES;
	} else if (NEON_SWIFTUI && input.neonComposed) {
		input.neonComposed = NO;
		if (input.neonMaxLength >= 0 && (NSInteger)now.length > input.neonMaxLength) {
			now = cutTo(now, input.neonMaxLength);
			showText(input, now, caretOf(input));
		}
		if (input.neonHeldValue) dispatch_async(dispatch_get_main_queue(), ^{
			NSString *held = input.neonHeldValue;
			if (!held || input.markedTextRange) return;
			input.neonHeldValue = nil;
			[input neonSetText:held];
		});
	}
	neonInputEvent(input, 0, now);
}

// The part of a typed or pasted text that maxLength leaves room for goes in, as in RN's textInputShouldChangeText.
static BOOL allowChange(UIView<NeonComposing> *input, NSString *now, NSRange range, NSString *text) {
	if (input.neonMaxLength < 0 || (NEON_SWIFTUI && (input.markedTextRange || text.length == 0))) return YES;
	NSInteger room = input.neonMaxLength - (NSInteger)(now.length - range.length);
	if ((NSInteger)text.length <= room) return YES;
	NSString *part = NEON_SWIFTUI ? cutTo(text, room) : @"";
	if (part.length) {
		showText(input, [now stringByReplacingCharactersInRange:range withString:part], (NSInteger)(range.location + part.length));
		reportText(input, [now stringByReplacingCharactersInRange:range withString:part]);
	}
	return NO;
}

static BOOL holdsValue(UIView<NeonComposing> *input, NSString *text) {
	input.neonHeldValue = NEON_SWIFTUI && input.markedTextRange && text.length ? text : nil;
	return input.neonHeldValue != nil;
}

@implementation NeonInput
@synthesize neonHeldValue, neonComposed, neonMaxLength;

- (void)neonSetText:(NSString *)text {
	if ([self.text isEqualToString:text]) return;
	self.neonWriting = YES;
	self.text = text;
	self.neonWriting = NO;
}

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.delegate = self;
		self.neonBlurOnSubmit = YES;
		self.neonMaxLength = -1;
		self.textColor = [UIColor whiteColor];
		self.font = [UIFont systemFontOfSize:17];
		[self addTarget:self action:@selector(neonChanged) forControlEvents:UIControlEventEditingChanged];
	}
	return self;
}

- (CGRect)textRectForBounds:(CGRect)bounds { return UIEdgeInsetsInsetRect([super textRectForBounds:bounds], self.neonInsets); }
- (CGRect)editingRectForBounds:(CGRect)bounds { return UIEdgeInsetsInsetRect([super editingRectForBounds:bounds], self.neonInsets); }
- (CGRect)placeholderRectForBounds:(CGRect)bounds {
	if (NEON_SWIFTUI) return [self textRectForBounds:bounds];
	return UIEdgeInsetsInsetRect([super placeholderRectForBounds:bounds], self.neonInsets);
}

- (CGSize)sizeThatFits:(CGSize)size {
	UIEdgeInsets insets = self.neonInsets;
	if (NEON_SWIFTUI) self.neonInsets = UIEdgeInsetsZero;
	CGSize fit = [super sizeThatFits:size];
	self.neonInsets = insets;
	return CGSizeMake(fit.width + insets.left + insets.right, fit.height + insets.top + insets.bottom);
}

- (void)neonChanged {
	if (!self.neonWriting) reportText(self, self.text);
}

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
	if (self.window && self.neonAutoFocus) dispatch_async(dispatch_get_main_queue(), ^{ [self becomeFirstResponder]; });
}

- (void)textFieldDidChangeSelection:(UITextField *)field {
	if (self.neonWriting) return;
	UITextRange *range = field.selectedTextRange;
	if (!range) return;
	NSInteger start = [field offsetFromPosition:field.beginningOfDocument toPosition:range.start];
	NSInteger end = [field offsetFromPosition:field.beginningOfDocument toPosition:range.end];
	neonInputEvent(self, 9, [NSString stringWithFormat:@"%ld,%ld", (long)start, (long)end]);
}

- (void)neonSelect:(const char *)value {
	long start = 0, end = 0;
	if (sscanf(value, "%ld,%ld", &start, &end) != 2) return;
	UITextPosition *from = [self positionFromPosition:self.beginningOfDocument offset:MIN(start, (long)self.text.length)];
	UITextPosition *to = [self positionFromPosition:self.beginningOfDocument offset:MIN(end, (long)self.text.length)];
	if (!from || !to) return;
	self.neonWriting = YES;
	self.selectedTextRange = [self textRangeFromPosition:from toPosition:to];
	self.neonWriting = NO;
}

- (void)textFieldDidBeginEditing:(UITextField *)field { neonInputEvent(self, 1, self.text); }
- (void)textFieldDidEndEditing:(UITextField *)field { neonInputEvent(self, 2, self.text); }

- (void)paste:(id)sender {
	self.neonPasting = YES;
	[super paste:sender];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
	tellKey(self, @"\n");
	neonInputEvent(self, 3, self.text);
	if (self.neonBlurOnSubmit) [self resignFirstResponder];
	return NO;
}

- (BOOL)textField:(UITextField *)field shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
	if (!self.neonPasting) tellKey(self, string);
	self.neonPasting = NO;
	return allowChange(self, self.text, range, string);
}

@end

static UIKeyboardType keyboardType(const char *value) {
	if (strcmp(value, "numeric") == 0 || strcmp(value, "number-pad") == 0) return UIKeyboardTypeNumberPad;
	if (strcmp(value, "decimal-pad") == 0) return UIKeyboardTypeDecimalPad;
	if (strcmp(value, "phone-pad") == 0) return UIKeyboardTypePhonePad;
	if (strcmp(value, "email-address") == 0) return UIKeyboardTypeEmailAddress;
	if (strcmp(value, "url") == 0) return UIKeyboardTypeURL;
	return UIKeyboardTypeDefault;
}

static UIReturnKeyType returnKeyType(const char *value) {
	if (strcmp(value, "go") == 0) return UIReturnKeyGo;
	if (strcmp(value, "next") == 0) return UIReturnKeyNext;
	if (strcmp(value, "search") == 0) return UIReturnKeySearch;
	if (strcmp(value, "send") == 0) return UIReturnKeySend;
	return UIReturnKeyDone;
}

static void setInputProp(NeonInput *input, const char *name, const char *value) {
	BOOL yes = strcmp(value, "true") == 0;
	BOOL defaultYes = value[0] == '\0' || yes;
	NSString *text = [NSString stringWithUTF8String:value];
	if (strcmp(name, "value") == 0) {
		if (!holdsValue(input, text)) [input neonSetText:text];
	} else if (strcmp(name, "defaultValue") == 0) {
		if (input.text.length == 0) input.text = text;
	} else if (strcmp(name, "placeholder") == 0) input.placeholder = text;
	else if (strcmp(name, "placeholderTextColor") == 0) {
		input.attributedPlaceholder = [[NSAttributedString alloc] initWithString:input.placeholder ?: @"" attributes:@{ NSForegroundColorAttributeName: neonCssColor(value, UIColor.placeholderTextColor) }];
	} else if (strcmp(name, "editable") == 0) input.enabled = defaultYes;
	else if (strcmp(name, "secureTextEntry") == 0) input.secureTextEntry = yes;
	else if (strcmp(name, "keyboardType") == 0) input.keyboardType = keyboardType(value);
	else if (strcmp(name, "returnKeyType") == 0) input.returnKeyType = returnKeyType(value);
	else if (strcmp(name, "inputAccessoryViewID") == 0) setInputAccessoryID(input, value);
	else if (strcmp(name, "autoCorrect") == 0) input.autocorrectionType = value[0] == '\0' ? UITextAutocorrectionTypeDefault : yes ? UITextAutocorrectionTypeYes : UITextAutocorrectionTypeNo;
	else if (strcmp(name, "autoCapitalize") == 0) {
		input.autocapitalizationType = strcmp(value, "none") == 0 ? UITextAutocapitalizationTypeNone :
			strcmp(value, "words") == 0 ? UITextAutocapitalizationTypeWords :
			strcmp(value, "characters") == 0 ? UITextAutocapitalizationTypeAllCharacters : UITextAutocapitalizationTypeSentences;
	} else if (strcmp(name, "blurOnSubmit") == 0) input.neonBlurOnSubmit = defaultYes;
	else if (strcmp(name, "autoFocus") == 0) {
		input.neonAutoFocus = yes;
		if (yes && input.window) [input becomeFirstResponder];
	} else if (strcmp(name, "textInsets") == 0) {
		float left = 0, top = 0, right = 0, bottom = 0;
		if (sscanf(value, "%f,%f,%f,%f", &left, &top, &right, &bottom) == 4) {
			input.neonInsets = UIEdgeInsetsMake(top, left, bottom, right);
			[input setNeedsLayout];
		}
	} else if (strcmp(name, "maxLength") == 0) input.neonMaxLength = value[0] == '\0' ? -1 : atoi(value);
	else if (strcmp(name, "selection") == 0) [input neonSelect:value];
}

@implementation NeonTextArea
@synthesize neonHeldValue, neonComposed, neonMaxLength;

- (void)didMoveToWindow {
	[super didMoveToWindow];
	neonRehandLayerTracks(self);
	if (self.window && self.neonAutoFocus) dispatch_async(dispatch_get_main_queue(), ^{ [self becomeFirstResponder]; });
}

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame textContainer:nil];
	if (self) {
		self.delegate = self;
		self.neonMaxLength = -1;
		self.backgroundColor = [UIColor clearColor];
		self.textColor = [UIColor whiteColor];
		self.font = [UIFont systemFontOfSize:17];
		self.textContainer.lineFragmentPadding = 0;
		self.textContainerInset = UIEdgeInsetsZero;
		_neonPlaceholder = [[UILabel alloc] initWithFrame:CGRectZero];
		_neonPlaceholder.textColor = UIColor.placeholderTextColor;
		_neonPlaceholder.numberOfLines = 0;
		[self addSubview:_neonPlaceholder];
	}
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	UIEdgeInsets inset = self.textContainerInset;
	CGFloat width = MAX(0, self.bounds.size.width - inset.left - inset.right);
	CGSize fit = [self.neonPlaceholder sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
	self.neonPlaceholder.frame = CGRectMake(inset.left, inset.top, width, fit.height);
	self.neonPlaceholder.font = self.font;
	self.neonPlaceholder.hidden = self.text.length > 0;
}

- (void)neonSetText:(NSString *)text {
	if ([self.text isEqualToString:text]) return;
	self.neonWriting = YES;
	self.text = text;
	self.neonWriting = NO;
	[self setNeedsLayout];
}

- (void)textViewDidChange:(UITextView *)view {
	[self setNeedsLayout];
	if (!self.neonWriting) reportText(self, self.text);
}

- (void)textViewDidChangeSelection:(UITextView *)view {
	if (self.neonWriting) return;
	NSRange range = view.selectedRange;
	neonInputEvent(self, 9, [NSString stringWithFormat:@"%lu,%lu", (unsigned long)range.location, (unsigned long)(range.location + range.length)]);
}

- (void)textViewDidBeginEditing:(UITextView *)view { neonInputEvent(self, 1, self.text); }
- (void)textViewDidEndEditing:(UITextView *)view { neonInputEvent(self, 2, self.text); }

- (void)paste:(id)sender {
	self.neonPasting = YES;
	[super paste:sender];
}

- (BOOL)textView:(UITextView *)view shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
	if (!self.neonPasting) tellKey(self, text);
	self.neonPasting = NO;
	if (self.neonBlurOnSubmit && [text isEqualToString:@"\n"]) {
		neonInputEvent(self, 3, self.text);
		[self resignFirstResponder];
		return NO;
	}
	return allowChange(self, self.text, range, text);
}

@end

static void setTextAreaProp(NeonTextArea *area, const char *name, const char *value) {
	BOOL yes = strcmp(value, "true") == 0;
	BOOL defaultYes = value[0] == '\0' || yes;
	NSString *text = [NSString stringWithUTF8String:value];
	if (strcmp(name, "value") == 0) { if (!holdsValue(area, text)) [area neonSetText:text]; }
	else if (strcmp(name, "defaultValue") == 0) { if (area.text.length == 0) [area neonSetText:text]; }
	else if (strcmp(name, "placeholder") == 0) { area.neonPlaceholder.text = text; [area setNeedsLayout]; }
	else if (strcmp(name, "placeholderTextColor") == 0) area.neonPlaceholder.textColor = neonCssColor(value, UIColor.placeholderTextColor);
	else if (strcmp(name, "editable") == 0) area.editable = defaultYes;
	else if (strcmp(name, "secureTextEntry") == 0) area.secureTextEntry = yes;
	else if (strcmp(name, "keyboardType") == 0) area.keyboardType = keyboardType(value);
	else if (strcmp(name, "returnKeyType") == 0) area.returnKeyType = value[0] ? returnKeyType(value) : UIReturnKeyDefault;
	else if (strcmp(name, "inputAccessoryViewID") == 0) setInputAccessoryID(area, value);
	else if (strcmp(name, "autoCorrect") == 0) area.autocorrectionType = value[0] == '\0' ? UITextAutocorrectionTypeDefault : yes ? UITextAutocorrectionTypeYes : UITextAutocorrectionTypeNo;
	else if (strcmp(name, "autoCapitalize") == 0) {
		area.autocapitalizationType = strcmp(value, "none") == 0 ? UITextAutocapitalizationTypeNone :
			strcmp(value, "words") == 0 ? UITextAutocapitalizationTypeWords :
			strcmp(value, "characters") == 0 ? UITextAutocapitalizationTypeAllCharacters : UITextAutocapitalizationTypeSentences;
	} else if (strcmp(name, "blurOnSubmit") == 0) area.neonBlurOnSubmit = yes;
	else if (strcmp(name, "autoFocus") == 0) { if (yes) dispatch_async(dispatch_get_main_queue(), ^{ [area becomeFirstResponder]; }); }
	else if (strcmp(name, "textInsets") == 0) {
		float left = 0, top = 0, right = 0, bottom = 0;
		if (sscanf(value, "%f,%f,%f,%f", &left, &top, &right, &bottom) == 4) {
			area.textContainerInset = UIEdgeInsetsMake(top, left, bottom, right);
			[area setNeedsLayout];
		}
	} else if (strcmp(name, "maxLength") == 0) area.neonMaxLength = value[0] == '\0' ? -1 : atoi(value);
	else if (strcmp(name, "selection") == 0) {
		long start = 0, end = 0;
		if (sscanf(value, "%ld,%ld", &start, &end) == 2) {
			NSUInteger length = area.text.length;
			NSUInteger from = MIN((NSUInteger)MAX(0, start), length);
			NSUInteger to = MIN((NSUInteger)MAX((long)from, end), length);
			area.neonWriting = YES;
			area.selectedRange = NSMakeRange(from, to - from);
			area.neonWriting = NO;
		}
	}
}

void neonInputProp(UIView *input, const char *name, const char *value) {
	if ([input isKindOfClass:NeonInput.class]) setInputProp((NeonInput *)input, name, value);
	else if ([input isKindOfClass:NeonTextArea.class]) setTextAreaProp((NeonTextArea *)input, name, value);
}

void neonInputDirection(UIView *input, NSWritingDirection direction) {
	if ([input isKindOfClass:UITextField.class]) {
		NSMutableDictionary<NSAttributedStringKey, id> *attributes = [((UITextField *)input).defaultTextAttributes mutableCopy];
		setParagraphDirection(attributes, direction);
		((UITextField *)input).defaultTextAttributes = attributes;
	} else if ([input isKindOfClass:UITextView.class]) {
		UITextView *area = (UITextView *)input;
		NSMutableDictionary<NSAttributedStringKey, id> *attributes = [area.typingAttributes mutableCopy];
		setParagraphDirection(attributes, direction);
		area.typingAttributes = attributes;
		if (area.textStorage.length) neonSetTextDirection(area.textStorage, direction);
	}
}
