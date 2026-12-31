#import "modules.h"

NSString *niModuleCall(NSString *name, NSString *arg) {
	NSRange dot = [name rangeOfString:@"."];
	NSString *domain = dot.location == NSNotFound ? name : [name substringToIndex:dot.location];
#if !TARGET_OS_WATCH
	if ([domain isEqualToString:@"actionsheet"]) return niActionSheetCall(name, arg);
#endif
	if ([domain isEqualToString:@"settings"]) return niSettingsCall(name, arg);
#if TARGET_OS_WATCH
	if ([domain isEqualToString:@"capture"]) return @"!ImagePicker: a watch has no photo library picker and no camera";
#else
	if ([domain isEqualToString:@"capture"]) return niCaptureCall(name, arg);
#endif
	if ([domain isEqualToString:@"sound"] || [domain isEqualToString:@"audio"] || [domain isEqualToString:@"recording"]) return niAudioCall(name, arg);
	NSLog(@"Neon niAppCall: unknown command %@", name);
	abort();
}
