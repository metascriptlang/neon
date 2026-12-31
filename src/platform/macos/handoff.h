#ifndef NEON_MACOS_HANDOFF_H
#define NEON_MACOS_HANDOFF_H

#ifndef MS_CLOSURE_DEFINED
#define MS_CLOSURE_DEFINED
typedef struct {
	void *fn;
	void *env;
} msClosure;
#endif

#ifdef __cplusplus
extern "C" {
#endif

// root is the NSView an owner hands over (Ion's windowRoot); sizes are in points.
void *nimAttach(void *root, float scale, float logicalWidth, float logicalHeight);
void nimDetach(void *handle);
void nimFrame(double timeMs);
void nimResize(void *handle, float scale, float logicalWidth, float logicalHeight);
void nimSetFrameRequester(msClosure requester);
int nimStoredAccessibility(const char *name, const char *value);
// The node whose accessibilityLabel is label in the root under the window's content, NULL without one; for a check.
void *nimLabelled(void *content, const char *label);
// Text layouts built since the process began, so a check can see that a colour change built none.
int nimLayoutsBuilt(void);
void nimShutdown(void);

#ifdef __cplusplus
}
#endif

#endif
