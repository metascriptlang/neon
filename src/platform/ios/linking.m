#include "../native/app.h"
#import "modules.h"
#import <UIKit/UIKit.h>

#if TARGET_OS_WATCH
const char *niLinkingCommand(const char *name, const char *arg) { return niAppCall(name, arg); }
#else
static NSString *g_initialUrl = @"";

NSString *niLinkingInitial(void) {
	return g_initialUrl;
}

void niLinkingLaunched(NSDictionary *launchOptions) {
	NSURL *url = launchOptions[UIApplicationLaunchOptionsURLKey];
	if (url == nil) {
		NSDictionary *activity = launchOptions[UIApplicationLaunchOptionsUserActivityDictionaryKey];
		url = ((NSUserActivity *)activity[@"UIApplicationLaunchOptionsUserActivityKey"]).webpageURL;
	}
	g_initialUrl = url ? url.absoluteString : @"";
}

// UIKit posts the launch options with this notification whichever delegate the app runs (Neon's UIKit host or Void's),
// so the initial URL needs nothing from the delegate.
__attribute__((constructor)) static void niLinkingWatchLaunch(void) {
	[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
		usingBlock:^(NSNotification *note) { niLinkingLaunched(note.userInfo); }];
}

static NSString *call(NSString *name, NSString *arg) {
	if ([name isEqualToString:@"linking.open"] || [name isEqualToString:@"linking.settings"]) {
		NSURL *url = [name isEqualToString:@"linking.settings"] ? [NSURL URLWithString:UIApplicationOpenSettingsURLString] : [NSURL URLWithString:arg];
		if (!url || ![UIApplication.sharedApplication canOpenURL:url]) return @"0";
		[UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
		return @"1";
	}
	if ([name isEqualToString:@"linking.canOpen"]) {
		NSURL *url = [NSURL URLWithString:arg];
		return url && [UIApplication.sharedApplication canOpenURL:url] ? @"1" : @"0";
	}
	if ([name isEqualToString:@"linking.initial"]) return niLinkingInitial();
	NSLog(@"Neon niAppCall: unknown command %@", name);
	abort();
}

const char *niLinkingCommand(const char *name, const char *arg) {
	return niAppReply(call(@(name), @(arg ? arg : "")));
}
#endif
