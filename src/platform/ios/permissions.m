#import "modules.h"
#import <AVFoundation/AVFoundation.h>
#import <UserNotifications/UserNotifications.h>

enum { REPLY_EVENT = 9 };

static NSString *reply(NSString *status, BOOL canAskAgain) {
	return [@[status, canAskAgain ? @"1" : @"0"] componentsJoinedByString:NIField];
}

#if TARGET_OS_WATCH
static NSString *microphoneStatus(void) {
	switch (AVAudioApplication.sharedInstance.recordPermission) {
	case AVAudioApplicationRecordPermissionUndetermined: return reply(@"undetermined", YES);
	case AVAudioApplicationRecordPermissionGranted: return reply(@"granted", NO);
	default: return reply(@"denied", NO);
	}
}
#else
static NSString *mediaStatus(AVMediaType type) {
	switch ([AVCaptureDevice authorizationStatusForMediaType:type]) {
	case AVAuthorizationStatusNotDetermined: return reply(@"undetermined", YES);
	case AVAuthorizationStatusAuthorized: return reply(@"granted", NO);
	default: return reply(@"denied", NO);
	}
}
#endif

static NSString *missingUsage(NSString *name, NSString *key) {
	if ([NSBundle.mainBundle objectForInfoDictionaryKey:key]) return nil;
	return [NSString stringWithFormat:@"!Permissions.request(%@): add %@ to the app's Info.plist", name, key];
}

static void answer(NSString *requestId, NSString *value) {
	dispatch_async(dispatch_get_main_queue(), ^{
		niAppEmit(REPLY_EVENT, [@[requestId, value] componentsJoinedByString:NIField]);
	});
}

static NSString *notificationStatus(UNAuthorizationStatus status) {
	switch (status) {
	case UNAuthorizationStatusNotDetermined: return reply(@"undetermined", YES);
	case UNAuthorizationStatusDenied: return reply(@"denied", NO);
	default: return reply(@"granted", NO);
	}
}

static NSString *check(NSString *requestId, NSString *name) {
#if TARGET_OS_WATCH
	if ([name isEqualToString:@"camera"]) return @"!Permissions: a watch has no camera";
	if ([name isEqualToString:@"microphone"]) return microphoneStatus();
#else
	if ([name isEqualToString:@"camera"]) return mediaStatus(AVMediaTypeVideo);
	if ([name isEqualToString:@"microphone"]) return mediaStatus(AVMediaTypeAudio);
#endif
	if ([name isEqualToString:@"location"]) return niLocationPermission();
	if ([name isEqualToString:@"notifications"]) {
		[UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
			answer(requestId, notificationStatus(settings.authorizationStatus));
		}];
		return @"";
	}
	return [NSString stringWithFormat:@"!Permissions: unknown permission %@", name];
}

#if TARGET_OS_WATCH
static NSString *requestMicrophone(NSString *requestId, NSString *name) {
	NSString *now = microphoneStatus();
	if (![now hasPrefix:@"undetermined"]) return now;
	NSString *missing = missingUsage(name, @"NSMicrophoneUsageDescription");
	if (missing) return missing;
	[AVAudioApplication requestRecordPermissionWithCompletionHandler:^(BOOL granted) { answer(requestId, microphoneStatus()); }];
	return @"";
}
#else
static NSString *requestMedia(NSString *requestId, NSString *name, AVMediaType type, NSString *key) {
	NSString *now = mediaStatus(type);
	if (![now hasPrefix:@"undetermined"]) return now;
	NSString *missing = missingUsage(name, key);
	if (missing) return missing;
	[AVCaptureDevice requestAccessForMediaType:type completionHandler:^(BOOL granted) {
		answer(requestId, mediaStatus(type));
	}];
	return @"";
}
#endif

static NSString *request(NSString *requestId, NSString *name) {
#if TARGET_OS_WATCH
	if ([name isEqualToString:@"camera"]) return check(requestId, name);
	if ([name isEqualToString:@"microphone"]) return requestMicrophone(requestId, name);
#else
	if ([name isEqualToString:@"camera"]) return requestMedia(requestId, name, AVMediaTypeVideo, @"NSCameraUsageDescription");
	if ([name isEqualToString:@"microphone"]) return requestMedia(requestId, name, AVMediaTypeAudio, @"NSMicrophoneUsageDescription");
#endif
	if ([name isEqualToString:@"location"]) {
		NSString *now = niLocationPermission();
		if (![now hasPrefix:@"undetermined"]) return now;
		NSString *missing = missingUsage(name, @"NSLocationWhenInUseUsageDescription");
		if (missing) return missing;
		niLocationAuthorize(^{ answer(requestId, niLocationPermission()); });
		return @"";
	}
	if ([name isEqualToString:@"notifications"]) {
		UNAuthorizationOptions options = UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge;
		[UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:options completionHandler:^(BOOL granted, NSError *error) {
			[UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
				answer(requestId, notificationStatus(settings.authorizationStatus));
			}];
		}];
		return @"";
	}
	return [NSString stringWithFormat:@"!Permissions: unknown permission %@", name];
}

static NSString *call(NSString *name, NSString *arg) {
	NSRange split = [arg rangeOfString:NIField];
	NSString *requestId = split.location == NSNotFound ? arg : [arg substringToIndex:split.location];
	NSString *rest = split.location == NSNotFound ? @"" : [arg substringFromIndex:split.location + 1];
	if ([name isEqualToString:@"permission.check"]) return check(requestId, rest);
	if ([name isEqualToString:@"permission.request"]) return request(requestId, rest);
	if ([name isEqualToString:@"permissionsAndroid.check"]) return @"0";
	if ([name isEqualToString:@"permissionsAndroid.rationale"]) return @"0";
	if ([name isEqualToString:@"permissionsAndroid.request"]) {
		NSUInteger count = [rest componentsSeparatedByString:@","].count;
		NSMutableArray *denied = [NSMutableArray array];
		for (NSUInteger i = 0; i < count; i++) [denied addObject:@"denied"];
		return [denied componentsJoinedByString:NIField];
	}
	NSLog(@"Neon niAppCall: unknown command %@", name);
	abort();
}

const char *niPermissionCommand(const char *name, const char *arg) {
	return niAppReply(call(@(name), @(arg ? arg : "")));
}
