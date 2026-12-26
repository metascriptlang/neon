#pragma once
#include <stdint.h>

// Keys, presses and menu clicks of a macOS program's one window, built as AppKit builds a device's. mods: 1 shift,
// 4 option, 8 command. Points are the content's, from its top left.
int32_t diActive(void);
void diActivate(void);
void diKey(int32_t keyCode, int32_t mods);
void diPress(double x, double y, int32_t mods);
// The cursor goes there first, as a hand would take it.
void diButton(double x, double y, int32_t down);
// The mouse goes on by dx, dy; the event's place stays that of the last button.
void diMoveBy(int32_t dx, int32_t dy);
int32_t diMenuEnabled(const char *menu, const char *title);
void diMenuClick(const char *menu, const char *title);
