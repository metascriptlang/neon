#include <TargetConditionals.h>
#define NEON_SWIFTUI 1
#if TARGET_OS_OSX
#include "../macos/input.m"
#elif TARGET_OS_IOS
#include "../ios/input.m"
#endif
