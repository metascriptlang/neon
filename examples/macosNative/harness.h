#ifndef NEON_MACOS_HARNESS_H
#define NEON_MACOS_HARNESS_H

#ifdef __cplusplus
extern "C" {
#endif

// Coordinates are window points from the content's top-left; colours are sRGB bytes.
int harnessIsCheck(void);
void harnessExpect(const char *name, int x, int y, int r, int g, int b);
void harnessExpectCount(const char *name, int x, int y, int width, int height, int r, int g, int b, int tolerance, int minCount, int maxCount);
void harnessLayout(const char *name, float width, float height);
void harnessExpectCentre(const char *name, const char *layout, int left, int top, int r, int g, int b);
// The layout's size against the same text measured here by the text engine of the host, allowing one point above: yoga lays out on whole points.
void harnessExpectSize(const char *layout, const char *text, float fontSize, int bold, float maxWidth);
// The same, with the measure limited to lines lines and the last one truncated at its tail.
void harnessExpectLines(const char *layout, const char *text, float fontSize, int bold, float maxWidth, int lines);
// Two boxes of one size hold the same picture, which is not empty: at most allowed of a hundred of its pixels differ.
void harnessExpectSame(const char *name, int x, int y, int x2, int y2, int width, int height, int allowed);
int harnessSample(const char *title);
void harnessClick(const char *title, int x, int y);
void harnessPointer(const char *title, int kind, int x, int y);
// A pixel-unit wheel event of the given points; negative moves the content up, as a scroll down does.
void harnessWheel(const char *title, int x, int y, int points);
// The drawables Metal layers have given since the first call.
int harnessDrawables(void);
// "\n" is Return, "\b" Delete and "\x1b" Escape.
int harnessPostKeys(const char *title, const char *keys);
// The first responder's NSTextInputClient, as an input method drives it: marked text, then a commit replacing it.
void harnessCompose(const char *title, const char *marked);
void harnessCommit(const char *title, const char *text);
int harnessFocusedText(const char *title);
int harnessFocusedAutoCorrect(const char *title);
int harnessDefaultAutoCorrect(void);
int harnessFocusedFieldEditor(const char *title);
// niMeasureInWindow on the view whose accessibilityLabel is label: "x,y,w,h" on success, else its return code.
const char *harnessMeasure(const char *title, const char *label);
// niMeasureInWindow on a view that was never attached.
int harnessMeasureDetached(void);
// Hides the view by AppKit: 1, or 0 on a host whose nodes are no views and cannot be hidden behind its back.
int harnessHide(const char *title, const char *label);
// niMeasureInWindow on the Neon root, the view niContainerView answers.
const char *harnessMeasureRoot(void);
// Each NSSwitch in the window in view-tree order, 1 for on and 0 for off.
const char *harnessSwitchStates(const char *title);
// The element NSAccessibility reaches from the content view whose label (a Text: its value) is label, as "role|value|min|max|help|enabled|selected|expanded"
// with "-" for nothing, or "none" when the walk over accessibilityChildren never meets it.
const char *harnessAccessibility(const char *title, const char *label);
// accessibilityPerformPress on that element, and the handler of its custom action named actionLabel: 1 when performed, 0 when refused or absent.
int harnessAccessibilityPress(const char *title, const char *label);
int harnessAccessibilityAction(const char *title, const char *label, const char *actionLabel);
// The first WKWebView's page, snapshotted by WebKit (asynchronous); then a pixel in web view points as 0xRRGGBB,
// or -1 before the snapshot arrives.
void harnessSnapshotWeb(const char *title);
int harnessWebPixel(int x, int y);
// Remembers the window's web views and videos without holding them, and tells how many of those are still live.
void harnessWatch(const char *title);
int harnessLive(void);

#ifdef __cplusplus
}
#endif

#endif
