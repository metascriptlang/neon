#include <TargetConditionals.h>
#if TARGET_OS_OSX
#include "../macos/input.m"
#elif TARGET_OS_IOS
#include "../ios/input.m"
#endif
