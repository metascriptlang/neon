#import <UIKit/UIKit.h>
#include "keys.h"

static __weak UIResponder<UITextInput> *g_first;

@interface UIResponder (NeonExampleKeys)
- (void)neonExampleKeys:(id)sender;
@end
@implementation UIResponder (NeonExampleKeys)
- (void)neonExampleKeys:(id)sender { (void)sender; g_first = [self conformsToProtocol:@protocol(UITextInput)] ? (id)self : nil; }
@end

static UIResponder<UITextInput> *first(void) {
	g_first = nil;
	[UIApplication.sharedApplication sendAction:@selector(neonExampleKeys:) to:nil from:nil forEvent:nil];
	return g_first;
}

void keysCompose(const char *text) {
	NSString *marked = @(text);
	[first() setMarkedText:marked selectedRange:NSMakeRange(marked.length, 0)];
}
void keysCommit(const char *text) {
	[first() setMarkedText:@(text) selectedRange:NSMakeRange(@(text).length, 0)];
	[first() unmarkText];
}
void keysInsert(const char *text) {
	if (text[0] == 8) [first() deleteBackward];
	else [first() insertText:@(text)];
}

void keysPaste(const char *text) {
	UIPasteboard.generalPasteboard.string = @(text);
	[first() paste:nil];
}

static const char *kept(NSString *text) {
	static char *held;
	free(held);
	return held = strdup(text.UTF8String);
}

const char *keysShown(void) {
	UIResponder<UITextInput> *at = first();
	if (!at) return "none";
	NSString *text = [at textInRange:[at textRangeFromPosition:at.beginningOfDocument toPosition:at.endOfDocument]] ?: @"";
	NSString *marked = at.markedTextRange ? [at textInRange:at.markedTextRange] : @"";
	UITextRange *chosen = at.selectedTextRange;
	return kept([NSString stringWithFormat:@"%@|%@|%ld,%ld", text, marked,
		(long)[at offsetFromPosition:at.beginningOfDocument toPosition:chosen.start], (long)[at offsetFromPosition:at.beginningOfDocument toPosition:chosen.end]]);
}

const char *keysPlace(void) {
	UIResponder<UITextInput> *at = first();
	UIScrollView *area = [at isKindOfClass:UIScrollView.class] ? (UIScrollView *)at : nil;
	return kept([NSString stringWithFormat:@"%d %d %@", (int)area.contentOffset.y, area.contentSize.height > area.bounds.size.height + 1, at.inputAccessoryView ? NSStringFromClass(at.inputAccessoryView.class) : @"no accessory"]);
}
