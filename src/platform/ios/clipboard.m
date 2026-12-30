#import "modules.h"
#import <UIKit/UIKit.h>

const char *niClipboardCommand(const char *name, const char *arg) {
	NSString *command = @(name);
#if TARGET_OS_WATCH
	NSLog(@"Neon %@: a watch has no clipboard", command);
	abort();
#else
	if ([command isEqualToString:@"clipboard.get"]) return niAppReply(UIPasteboard.generalPasteboard.string ?: @"");
	if ([command isEqualToString:@"clipboard.set"]) {
		UIPasteboard.generalPasteboard.string = @(arg ? arg : "");
		return niAppReply(@"");
	}
	NSLog(@"Neon niAppCall: unknown command %@", command);
	abort();
#endif
}
