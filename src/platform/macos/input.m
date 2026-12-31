#import "input.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

// Under the SwiftUI host alone (../swiftui/input.m), so that the AppKit host stays as it was: maxLength holds for a composition too,
// once it is over, and a Tab, which moves the focus inside AppKit's own textDidEndEditing, tells the blur before the next focus.
#ifndef NEON_SWIFTUI
#define NEON_SWIFTUI 0
#endif

// --- TextInput: RN macOS's RCTUITextField (an NSTextField over the window's field editor, a secure cell
// for secureTextEntry) and RCTUITextView (an NSTextView in an NSScrollView) inside a NeonView ---

NSTextAlignment neonTextAlignment(const char *value) {
	if (!strcmp(value, "") || !strcmp(value, "auto")) return NSTextAlignmentNatural;
	if (!strcmp(value, "left")) return NSTextAlignmentLeft;
	if (!strcmp(value, "right")) return NSTextAlignmentRight;
	if (!strcmp(value, "center")) return NSTextAlignmentCenter;
	if (!strcmp(value, "justify")) return NSTextAlignmentJustified;
	char message[128];
	snprintf(message, sizeof message, "textAlign \"%s\"", value);
	neonUnimplemented(message);
	return NSTextAlignmentNatural;
}

// RN macOS RCTTextPrimitivesConversions.h:30 (react-native-macos 8941740): auto is Natural, and RN falls back to Natural
// for a value it does not know (conversions.h:630); RCTAttributedTextUtils.mm:224 puts it on the paragraph style.
NSWritingDirection neonWritingDirection(const char *value) {
	if (!strcmp(value, "ltr")) return NSWritingDirectionLeftToRight;
	if (!strcmp(value, "rtl")) return NSWritingDirectionRightToLeft;
	return NSWritingDirectionNatural;
}

@interface NeonFieldCell : NSTextFieldCell
@property(nonatomic) BOOL autoCorrect;
@end

@implementation NeonFieldCell
- (NSText *)setUpFieldEditorAttributes:(NSText *)text {
	NSTextView *editor = (NSTextView *)[super setUpFieldEditorAttributes:text];
	editor.automaticSpellingCorrectionEnabled = self.autoCorrect;
	return editor;
}
@end

@interface NeonSecureFieldCell : NSSecureTextFieldCell
@end

@implementation NeonSecureFieldCell
- (NSText *)setUpFieldEditorAttributes:(NSText *)text {
	NSTextView *editor = (NSTextView *)[super setUpFieldEditorAttributes:text];
	editor.automaticSpellingCorrectionEnabled = NO;
	return editor;
}
@end

@interface NeonField : NSTextField
@property(nonatomic, weak) NeonInput *owner;
@end

// AppKit requires a secure field editor's delegate to be an NSSecureTextField.
@interface NeonSecureField : NSSecureTextField
@property(nonatomic, weak) NeonInput *owner;
@end

@interface NeonTextView : NSTextView
@property(nonatomic, weak) NeonInput *owner;
@end

static BOOL flagValue(const char *value, const char *name) {
	if (!strcmp(value, "true")) return YES;
	if (!strcmp(value, "false") || value[0] == '\0') return NO;
	char message[160];
	snprintf(message, sizeof message, "TextInput %s is not true or false: %s", name, value);
	neonFail(message);
	return NO;
}

@implementation NeonInput

- (instancetype)initMultiline:(BOOL)multiline {
	self = [super initWithFrame:NSZeroRect];
	if (self) {
		_multiline = multiline;
		_blurOnSubmit = !multiline;
		_editable = YES;
		_maxLength = -1;
		_fontSize = 17;
		_color = [NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:1];
		_alignment = NSTextAlignmentNatural;
		_placeholder = @"";
		if (multiline) {
			_scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
			_scroll.drawsBackground = NO;
			_scroll.hasVerticalScroller = YES;
			_scroll.autohidesScrollers = YES;
			_scroll.scrollerStyle = NSScrollerStyleOverlay;
			_scroll.automaticallyAdjustsContentInsets = NO;
			NeonTextView *textView = [[NeonTextView alloc] initWithFrame:NSZeroRect];
			textView.owner = self;
			_textView = textView;
			_textView.delegate = self;
			_defaultAutoCorrect = _textView.automaticSpellingCorrectionEnabled;
			_autoCorrect = _defaultAutoCorrect;
			_textView.drawsBackground = NO;
			_textView.richText = NO;
			_textView.verticallyResizable = YES;
			_textView.autoresizingMask = NSViewWidthSizable;
			_textView.textContainerInset = NSZeroSize;
			_textView.textContainer.lineFragmentPadding = 0;
			_textView.textContainer.widthTracksTextView = YES;
			_scroll.documentView = _textView;
			[self addSubview:_scroll];
		} else {
			_defaultAutoCorrect = [[NSTextView alloc] initWithFrame:NSZeroRect].automaticSpellingCorrectionEnabled;
			_autoCorrect = _defaultAutoCorrect;
			[self makeField:NO];
		}
		[self applyStyle];
	}
	return self;
}

- (void)makeField:(BOOL)secure {
	NSString *text = self.field ? self.field.stringValue : @"";
	[self.field removeFromSuperview];
	if (secure) {
		NeonSecureField *field = [[NeonSecureField alloc] initWithFrame:NSZeroRect];
		field.owner = self;
		self.field = (NSTextField *)field;
	} else {
		NeonField *field = [[NeonField alloc] initWithFrame:NSZeroRect];
		field.owner = self;
		self.field = field;
	}
	self.field.bordered = NO;
	self.field.bezeled = NO;
	self.field.drawsBackground = NO;
	self.field.focusRingType = NSFocusRingTypeNone;
	self.field.usesSingleLineMode = YES;
	self.field.cell.scrollable = YES;
	self.field.cell.wraps = NO;
	self.field.stringValue = text;
	[self addSubview:self.field];
	[self applyAutoCorrect];
	[self applyStyle];
	[self layoutContent];
}

- (NSFont *)font { return neonFont(self.family, self.fontSize, self.bold, NO); }

- (NSString *)text { return self.multiline ? self.textView.string : self.field.stringValue; }

- (NSTextView *)editor {
	if (self.multiline) return self.window.firstResponder == self.textView ? self.textView : nil;
	return (NSTextView *)self.field.currentEditor;
}

// The AppKit host finds the target itself (bridge.m nativeTarget); SwiftUI asks here, and a click on the padding is the field's.
- (NSView *)hitTest:(NSPoint)point {
	NSView *hit = [super hitTest:point];
	return hit == self ? [self editingView] : hit;
}

- (NSView *)editingView { return self.multiline ? self.textView : self.field; }

- (void)applyAutoCorrect {
	if (self.multiline) {
		self.textView.automaticSpellingCorrectionEnabled = self.autoCorrect;
	} else {
		BOOL secure = [self.field isKindOfClass:NeonSecureField.class];
		if (!secure) ((NeonFieldCell *)self.field.cell).autoCorrect = self.autoCorrect;
		NSTextView *editor = [self editor];
		if (editor) editor.automaticSpellingCorrectionEnabled = secure ? NO : self.autoCorrect;
	}
}

- (void)applyStyle {
	NSFont *font = [self font];
	self.writing += 1;
	if (self.multiline) {
		self.textView.font = font;
		self.textView.textColor = self.color;
		self.textView.alignment = self.alignment;
		self.textView.baseWritingDirection = self.direction;
		self.textView.editable = self.editable;
		self.textView.typingAttributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: self.color};
		self.textView.needsDisplay = YES;
	} else {
		self.field.font = font;
		self.field.textColor = self.color;
		self.field.alignment = self.alignment;
		self.field.baseWritingDirection = self.direction;
		self.field.editable = self.editable;
		self.field.selectable = YES;
		self.field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:self.placeholder attributes:@{
			NSFontAttributeName: font, NSForegroundColorAttributeName: self.placeholderColor ?: NSColor.placeholderTextColor}];
	}
	self.writing -= 1;
	[self layoutContent];
	neonRequestFrame();
}

- (NSRect)contentRect {
	NSEdgeInsets i = self.insets;
	return NSMakeRect(i.left, i.top, fmax(0, self.w - i.left - i.right), fmax(0, self.h - i.top - i.bottom));
}

- (void)layoutContent {
	if (self.multiline) {
		self.scroll.frame = [self contentRect];
		self.textView.minSize = NSMakeSize(0, self.scroll.contentSize.height);
		self.textView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
		self.textView.frame = NSMakeRect(0, 0, self.scroll.contentSize.width, fmax(self.textView.frame.size.height, self.scroll.contentSize.height));
	} else {
		self.field.frame = [self contentRect];
	}
}

- (void)setFrameSize:(NSSize)size {
	[super setFrameSize:size];
	[self layoutContent];
}

- (void)viewDidMoveToWindow {
	[super viewDidMoveToWindow];
	if (self.window && self.autoFocus) dispatch_async(dispatch_get_main_queue(), ^{ [self focus:YES]; });
}

- (void)write:(NSString *)text {
	if ([text isEqualToString:[self text]]) return;
	self.writing += 1;
	if (self.multiline) self.textView.string = text;
	else self.field.stringValue = text;
	NSTextView *editor = [self editor];
	if (editor) editor.selectedRange = NSMakeRange(text.length, 0);
	self.writing -= 1;
	neonRequestFrame();
}

- (void)select:(NSString *)value {
	long start = 0, end = 0;
	if (sscanf(value.UTF8String, "%ld,%ld", &start, &end) != 2) {
		char message[160];
		snprintf(message, sizeof message, "TextInput selection is not start,end: %s", value.UTF8String);
		neonFail(message);
	}
	NSTextView *editor = [self editor];
	if (!editor) {
		self.pendingSelection = value;
		return;
	}
	NSUInteger length = [self text].length;
	NSUInteger from = MIN((NSUInteger)MAX(0, start), length), to = MIN((NSUInteger)MAX((long)from, end), length);
	self.writing += 1;
	editor.selectedRange = NSMakeRange(from, to - from);
	self.writing -= 1;
	self.pendingSelection = nil;
}

- (void)focus:(BOOL)focused {
	NSWindow *window = self.window;
	if (!window) return;
	if (focused) {
		if (![self editor]) [window makeFirstResponder:[self editingView]];
	} else if ([self editor]) {
		[window makeFirstResponder:neonRestingResponder(self)];
	}
}

- (void)didFocus {
	neonInputEvent(self, 1, [self text]);
	if (self.pendingSelection) [self select:self.pendingSelection];
}

- (void)didBlur {
	if (self.writing == 0) neonInputEvent(self, 2, [self text]);
}

// An IME composition is no change until it commits, as on Windows.
- (void)didChange {
	NSTextView *editor = [self editor];
	if (editor.hasMarkedText) self.composed = YES;
	if (self.writing > 0 || editor.hasMarkedText) return;
	NSString *text = [self text];
	const BOOL composed = self.composed;
	self.composed = NO;
	if (NEON_SWIFTUI && composed && self.maxLength >= 0 && (NSInteger)text.length > self.maxLength) {
		NSUInteger most = (NSUInteger)self.maxLength, caret = editor.selectedRange.location;
		NSRange last = most ? [text rangeOfComposedCharacterSequenceAtIndex:most - 1] : NSMakeRange(0, 0);
		[self write:[text substringToIndex:NSMaxRange(last) > most ? last.location : most]];
		self.writing += 1;
		editor.selectedRange = NSMakeRange(MIN(caret, [self text].length), 0);
		self.writing -= 1;
	}
	neonInputEvent(self, 0, [self text]);
	if (self.multiline) neonRequestFrame();
}

- (void)didChangeSelection {
	NSTextView *editor = [self editor];
	if (self.writing > 0 || !editor) return;
	NSRange r = editor.selectedRange;
	neonInputEvent(self, 9, [NSString stringWithFormat:@"%lu,%lu", (unsigned long)r.location, (unsigned long)NSMaxRange(r)]);
}

- (BOOL)allowChange:(NSTextView *)editor range:(NSRange)range replacement:(NSString *)replacement {
	if (!replacement) return YES;
	NSString *wanted = self.upper ? replacement.uppercaseString : replacement;
	if (self.maxLength >= 0 && !editor.hasMarkedText) {
		NSInteger room = self.maxLength - (NSInteger)([self text].length - range.length);
		if (room <= 0 && wanted.length > 0) return NO;
		if ((NSInteger)wanted.length > room) wanted = [wanted substringToIndex:(NSUInteger)room];
	}
	if ([wanted isEqualToString:replacement]) return YES;
	[editor insertText:wanted replacementRange:range];
	return NO;
}

- (BOOL)command:(SEL)selector {
	if (selector == @selector(cancelOperation:)) {
		neonInputEvent(self, 16, @"Escape");
		[self focus:NO];
		return YES;
	}
	if (selector != @selector(insertNewline:)) return NO;
	if (self.multiline && !self.blurOnSubmit) return NO;
	neonInputEvent(self, 3, [self text]);
	if (self.blurOnSubmit) [self focus:NO];
	return YES;
}

- (NSSize)measure:(CGFloat)maxWidth {
	NSFont *font = [self font];
	NSEdgeInsets i = self.insets;
	NSLayoutManager *manager = [NSLayoutManager new];
	CGFloat height = [manager defaultLineHeightForFont:font];
	if (self.multiline && [self text].length) {
		NSTextStorage *storage = [[NSTextStorage alloc] initWithString:[self text] attributes:@{NSFontAttributeName: font}];
		NSTextContainer *container = [[NSTextContainer alloc] initWithSize:NSMakeSize(fmax(0, maxWidth - i.left - i.right), CGFLOAT_MAX)];
		container.lineFragmentPadding = 0;
		[manager addTextContainer:container];
		[storage addLayoutManager:manager];
		[manager ensureLayoutForTextContainer:container];
		NSRect used = NSUnionRect([manager usedRectForTextContainer:container], manager.extraLineFragmentUsedRect);
		height = used.size.height;
	}
	return NSMakeSize(maxWidth, ceilf((float)height) + (float)(i.top + i.bottom));
}

- (void)setProp:(const char *)name value:(const char *)value {
	NSString *text = @(value);
	if (!strcmp(name, "value")) [self write:text];
	else if (!strcmp(name, "defaultValue")) { if ([self text].length == 0) [self write:text]; }
	else if (!strcmp(name, "placeholder")) {
		self.placeholder = text;
		[self applyStyle];
	} else if (!strcmp(name, "placeholderTextColor")) {
		self.placeholderColor = value[0] ? neonCssColor(text) : nil;
		[self applyStyle];
	} else if (!strcmp(name, "editable")) {
		self.editable = value[0] == '\0' || flagValue(value, name);
		[self applyStyle];
	} else if (!strcmp(name, "secureTextEntry")) {
		BOOL secure = flagValue(value, name);
		if (self.multiline) { if (secure) neonFail("TextInput secureTextEntry on a multiline input"); }
		else if (secure != [self.field isKindOfClass:NeonSecureField.class]) [self makeField:secure];
	} else if (!strcmp(name, "multiline")) {
		if (flagValue(value, name) != self.multiline) neonFail("TextInput multiline changed after the input was created");
	} else if (!strcmp(name, "autoFocus")) {
		self.autoFocus = flagValue(value, name);
		if (self.autoFocus && self.window) [self focus:YES];
	} else if (!strcmp(name, "blurOnSubmit")) self.blurOnSubmit = value[0] == '\0' ? !self.multiline : flagValue(value, name);
	else if (!strcmp(name, "autoCapitalize")) {
		if (strcmp(value, "characters") && strcmp(value, "none") && strcmp(value, "sentences") && strcmp(value, "words") && value[0]) {
			char message[160];
			snprintf(message, sizeof message, "TextInput autoCapitalize is not none, sentences, words or characters: %s", value);
			neonFail(message);
		}
		self.upper = !strcmp(value, "characters");
	} else if (!strcmp(name, "maxLength")) self.maxLength = value[0] ? atol(value) : -1;
	else if (!strcmp(name, "autoCorrect")) {
		self.autoCorrect = value[0] == '\0' ? self.defaultAutoCorrect : flagValue(value, name);
		[self applyAutoCorrect];
	} else if (!strcmp(name, "keyboardType") || !strcmp(name, "returnKeyType") || !strcmp(name, "inputAccessoryViewID")) {}
	else if (!strcmp(name, "selection")) [self select:text];
	else if (!strcmp(name, "textInsets")) {
		float left = 0, top = 0, right = 0, bottom = 0;
		if (sscanf(value, "%f,%f,%f,%f", &left, &top, &right, &bottom) != 4) {
			char message[160];
			snprintf(message, sizeof message, "TextInput textInsets is not l,t,r,b: %s", value);
			neonFail(message);
		}
		self.insets = NSEdgeInsetsMake(top, left, bottom, right);
		[self layoutContent];
	} else if (!strcmp(name, "fontFamily")) {
		self.family = text;
		[self applyStyle];
	} else if (!strcmp(name, "textAlign")) {
		self.alignment = neonTextAlignment(value);
		[self applyStyle];
	} else if (!strcmp(name, "writingDirection")) {
		self.direction = neonWritingDirection(value);
		[self applyStyle];
	} else {
		char what[128];
		snprintf(what, sizeof what, "niSetProp(%s) on a TextInput", name);
		neonUnimplemented(what);
	}
}

- (void)textDidChange:(NSNotification *)note { (void)note; [self didChange]; }
- (void)textDidEndEditing:(NSNotification *)note { (void)note; [self didBlur]; }
- (void)textViewDidChangeSelection:(NSNotification *)note { (void)note; [self didChangeSelection]; }
- (BOOL)textView:(NSTextView *)view shouldChangeTextInRange:(NSRange)range replacementString:(NSString *)replacement {
	return [self allowChange:view range:range replacement:replacement];
}
- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)selector { (void)view; return [self command:selector]; }
@end

// AppKit sends a field's editing callbacks to the field itself as the field editor's delegate; both field
// classes hand them to their NeonInput.
#define NEON_FIELD_METHODS \
	- (BOOL)becomeFirstResponder { \
		BOOL became = [super becomeFirstResponder]; \
		if (became) [self.owner didFocus]; \
		return became; \
	} \
	- (void)textDidChange:(NSNotification *)note { \
		[super textDidChange:note]; \
		[self.owner didChange]; \
	} \
	- (void)textDidEndEditing:(NSNotification *)note { \
		if (NEON_SWIFTUI) [self.owner didBlur]; \
		[super textDidEndEditing:note]; \
		if (!NEON_SWIFTUI) [self.owner didBlur]; \
	} \
	- (void)textViewDidChangeSelection:(NSNotification *)note { (void)note; [self.owner didChangeSelection]; } \
	- (BOOL)textView:(NSTextView *)view shouldChangeTextInRange:(NSRange)range replacementString:(NSString *)replacement { \
		return [self.owner allowChange:view range:range replacement:replacement]; \
	} \
	- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)selector { (void)view; return [self.owner command:selector]; }

@implementation NeonField
+ (Class)cellClass { return NeonFieldCell.class; }
NEON_FIELD_METHODS
@end

@implementation NeonSecureField
+ (Class)cellClass { return NeonSecureFieldCell.class; }
NEON_FIELD_METHODS
@end

@implementation NeonTextView
// A single-line NSTextField takes an inactive window's first click and NSTextView does not; taking it here
// focuses every TextInput on that click, as the root presses a Pressable on it.
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }
- (BOOL)becomeFirstResponder {
	BOOL became = [super becomeFirstResponder];
	if (became) [self.owner didFocus];
	return became;
}
- (void)drawRect:(NSRect)dirty {
	[super drawRect:dirty];
	NeonInput *owner = self.owner;
	if (self.string.length || !owner.placeholder.length) return;
	[owner.placeholder drawAtPoint:self.textContainerOrigin withAttributes:@{
		NSFontAttributeName: [owner font], NSForegroundColorAttributeName: owner.placeholderColor ?: NSColor.placeholderTextColor}];
}
@end
