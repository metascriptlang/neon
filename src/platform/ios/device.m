#import "modules.h"
#import <UIKit/UIKit.h>
#if TARGET_OS_WATCH
#import <WatchKit/WatchKit.h>
#endif
#include <sys/utsname.h>

static NSString *joined(NSArray<NSString *> *fields) {
	return [fields componentsJoinedByString:NIField];
}

#if TARGET_OS_WATCH
// A watch has one tap for every impact.
static NSString *haptic(NSString *name, NSString *style) {
	WKHapticType type = WKHapticTypeClick;
	if ([name isEqualToString:@"haptics.notification"]) {
		type = [style isEqualToString:@"warning"] ? WKHapticTypeRetry : [style isEqualToString:@"error"] ? WKHapticTypeFailure : WKHapticTypeSuccess;
	}
	[WKInterfaceDevice.currentDevice playHaptic:type];
	return @"";
}
#else
static NSString *haptic(NSString *name, NSString *style) {
	if ([name isEqualToString:@"haptics.impact"]) {
		UIImpactFeedbackStyle feedback = UIImpactFeedbackStyleMedium;
		if ([style isEqualToString:@"light"]) feedback = UIImpactFeedbackStyleLight;
		else if ([style isEqualToString:@"heavy"]) feedback = UIImpactFeedbackStyleHeavy;
		else if ([style isEqualToString:@"soft"]) feedback = UIImpactFeedbackStyleSoft;
		else if ([style isEqualToString:@"rigid"]) feedback = UIImpactFeedbackStyleRigid;
		UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:feedback];
		[generator prepare];
		[generator impactOccurred];
		return @"";
	}
	if ([name isEqualToString:@"haptics.notification"]) {
		UINotificationFeedbackType type = UINotificationFeedbackTypeSuccess;
		if ([style isEqualToString:@"warning"]) type = UINotificationFeedbackTypeWarning;
		else if ([style isEqualToString:@"error"]) type = UINotificationFeedbackTypeError;
		UINotificationFeedbackGenerator *generator = [UINotificationFeedbackGenerator new];
		[generator prepare];
		[generator notificationOccurred:type];
		return @"";
	}
	UISelectionFeedbackGenerator *generator = [UISelectionFeedbackGenerator new];
	[generator prepare];
	[generator selectionChanged];
	return @"";
}
#endif

static NSString *hardware(void) {
	NSString *simulated = NSProcessInfo.processInfo.environment[@"SIMULATOR_MODEL_IDENTIFIER"];
	if (simulated.length) return simulated;
	struct utsname system;
	uname(&system);
	return @(system.machine);
}

static NSString *bundleValue(NSString *key) {
	id value = [NSBundle.mainBundle objectForInfoDictionaryKey:key];
	return [value isKindOfClass:NSString.class] ? value : @"";
}

#if TARGET_OS_WATCH
static WKInterfaceDevice *thisDevice(void) { return WKInterfaceDevice.currentDevice; }
static BOOL isPad(void) { return NO; }
static BOOL isCharging(void) { return thisDevice().batteryState == WKInterfaceDeviceBatteryStateCharging || thisDevice().batteryState == WKInterfaceDeviceBatteryStateFull; }
#else
static UIDevice *thisDevice(void) { return UIDevice.currentDevice; }
static BOOL isPad(void) { return thisDevice().userInterfaceIdiom == UIUserInterfaceIdiomPad; }
static BOOL isCharging(void) { return thisDevice().batteryState == UIDeviceBatteryStateCharging || thisDevice().batteryState == UIDeviceBatteryStateFull; }
#endif

static NSString *info(void) {
	NSString *name = bundleValue(@"CFBundleDisplayName");
	if (!name.length) name = bundleValue(@"CFBundleName");
	return joined(@[
		@"Apple", @"Apple", thisDevice().model, hardware(), thisDevice().systemName, thisDevice().systemVersion, name,
		NSBundle.mainBundle.bundleIdentifier ?: @"", bundleValue(@"CFBundleShortVersionString"), bundleValue(@"CFBundleVersion"),
		TARGET_OS_SIMULATOR ? @"1" : @"0", isPad() ? @"1" : @"0",
	]);
}

static NSString *battery(void) {
	thisDevice().batteryMonitoringEnabled = YES;
	const float charge = thisDevice().batteryLevel;
	return joined(@[charge < 0 ? @"" : [NSString stringWithFormat:@"%g", charge], isCharging() ? @"1" : @"0"]);
}

static NSString *measurement(NSLocale *locale) {
	NSString *system = [locale objectForKey:NSLocaleMeasurementSystem];
	if ([system isEqualToString:@"U.S."]) return @"us";
	if ([system isEqualToString:@"U.K."]) return @"uk";
	return system ? @"metric" : @"";
}

static NSString *localeRecord(NSString *tag, NSLocale *current) {
	NSLocale *locale = [NSLocale localeWithLocaleIdentifier:tag];
	NSString *language = [locale objectForKey:NSLocaleLanguageCode] ?: @"";
	NSString *script = [locale objectForKey:NSLocaleScriptCode] ?: @"";
	NSString *region = [locale objectForKey:NSLocaleCountryCode] ?: ([current objectForKey:NSLocaleCountryCode] ?: @"");
	NSLocale *regional = [NSLocale localeWithLocaleIdentifier:[NSString stringWithFormat:@"%@_%@", language, region]];
	BOOL rtl = [NSLocale characterDirectionForLanguage:language] == NSLocaleLanguageDirectionRightToLeft;
	NSArray<NSString *> *fahrenheit = @[@"US", @"BS", @"BZ", @"KY", @"PW", @"LR"];
	return joined(@[
		tag, language, script, region, rtl ? @"rtl" : @"ltr",
		[regional objectForKey:NSLocaleDecimalSeparator] ?: @"", [regional objectForKey:NSLocaleGroupingSeparator] ?: @"",
		measurement(regional), [regional objectForKey:NSLocaleCurrencyCode] ?: @"", [regional objectForKey:NSLocaleCurrencySymbol] ?: @"",
		region.length == 0 ? @"" : ([fahrenheit containsObject:region] ? @"fahrenheit" : @"celsius"),
	]);
}

static NSString *locales(void) {
	NSLocale *current = NSLocale.currentLocale;
	NSCalendar *calendar = NSCalendar.currentCalendar;
	NSString *hours = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:current];
	NSString *identifier = [calendar.calendarIdentifier isEqualToString:NSCalendarIdentifierGregorian] ? @"gregory" : calendar.calendarIdentifier;
	NSMutableArray<NSString *> *records = [NSMutableArray arrayWithObject:joined(@[
		identifier, NSTimeZone.localTimeZone.name, [hours containsString:@"a"] ? @"0" : @"1",
		[NSString stringWithFormat:@"%lu", (unsigned long)calendar.firstWeekday],
	])];
	for (NSString *tag in NSLocale.preferredLanguages) [records addObject:localeRecord(tag, current)];
	return [records componentsJoinedByString:NIRecord];
}

static NSString *unknown(NSString *name) {
	NSLog(@"Neon niAppCall: unknown command %@", name);
	abort();
}

const char *niHapticsCommand(const char *name, const char *arg) {
	NSString *command = @(name);
	if (![command hasPrefix:@"haptics."]) unknown(command);
	return niAppReply(haptic(command, @(arg ? arg : "")));
}

const char *niDeviceCommand(const char *name, const char *arg) {
	NSString *command = @(name);
	if ([command isEqualToString:@"device.info"]) return niAppReply(info());
	if ([command isEqualToString:@"device.battery"]) return niAppReply(battery());
	unknown(command);
	return "";
}

static NSUserDefaults *i18nDefaults(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"RCTI18nUtil_makeRTLFlipLeftAndRightStyles"];
	});
	return NSUserDefaults.standardUserDefaults;
}

static NSString *i18nFlag(BOOL value) { return value ? @"1" : @"0"; }

static NSString *i18nInfo(void) {
	NSUserDefaults *defaults = i18nDefaults();
	NSNumber *allowed = [defaults objectForKey:@"RCTI18nUtil_allowRTL"];
	BOOL deviceRTL = [NSParagraphStyle defaultWritingDirectionForLanguage:nil] == NSWritingDirectionRightToLeft;
	return joined(@[
		i18nFlag(allowed == nil || allowed.boolValue), i18nFlag([defaults boolForKey:@"RCTI18nUtil_forceRTL"]),
		i18nFlag([defaults boolForKey:@"RCTI18nUtil_makeRTLFlipLeftAndRightStyles"]), @"1", i18nFlag(deviceRTL),
		NSLocale.currentLocale.localeIdentifier,
	]);
}

static NSString *i18nSet(NSString *command, NSString *value) {
	NSDictionary<NSString *, NSString *> *keys = @{
		@"i18n.allowRTL": @"RCTI18nUtil_allowRTL",
		@"i18n.forceRTL": @"RCTI18nUtil_forceRTL",
		@"i18n.swapLeftAndRightInRTL": @"RCTI18nUtil_makeRTLFlipLeftAndRightStyles",
	};
	NSString *key = keys[command];
	if (key == nil) unknown(command);
	NSUserDefaults *defaults = i18nDefaults();
	[defaults setBool:[value isEqualToString:@"1"] forKey:key];
	[defaults synchronize];
	return @"";
}

const char *niLocaleCommand(const char *name, const char *arg) {
	NSString *command = @(name);
	if ([command isEqualToString:@"i18n.info"]) return niAppReply(i18nInfo());
	if ([command hasPrefix:@"i18n."]) return niAppReply(i18nSet(command, @(arg ? arg : "")));
	if (![command isEqualToString:@"locale.info"]) unknown(command);
	return niAppReply(locales());
}
