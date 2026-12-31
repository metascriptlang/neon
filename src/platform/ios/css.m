#include <TargetConditionals.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#import "component.h"
#include <stdlib.h>
#include <string.h>

// A #rgb or #rrggbb CSS colour, or the fallback; shared by the bridge and the component views (component.h).
UIColor *neonCssColor(const char *css, UIColor *fallback) {
	if (!css || css[0] != '#') return fallback;
	char hex[7];
	size_t n = strlen(css + 1);
	if (n == 3) {
		for (int i = 0; i < 3; i++) hex[2 * i] = hex[2 * i + 1] = css[1 + i];
	} else if (n == 6) memcpy(hex, css + 1, 6);
	else return fallback;
	hex[6] = '\0';
	char *end = NULL;
	unsigned long rgb = strtoul(hex, &end, 16);
	if (end != hex + 6) return fallback;
	return [UIColor colorWithRed:((rgb >> 16) & 0xff) / 255.0 green:((rgb >> 8) & 0xff) / 255.0 blue:(rgb & 0xff) / 255.0 alpha:1];
}
#endif
