#include <stdint.h>
void motionSampleLater(void *view, double firstMs, double secondMs);
void motionSampleNow(void *view);
double motionMediaMs(void);
double motionMainMs(void);
void motionAddWallAnimation(void *view, double durationMs);
void motionSampleWallLater(double firstMs, double secondMs);
int32_t motionSamplesReady(void);
double motionSampledOpacity(int32_t index);
double motionSampledX(int32_t index);
double motionSampledAtMs(int32_t index);
void motionCommit(void);
void motionDetach(void *view);
void motionReattach(void *view);
double motionCentreFromTop(void *view);
int32_t motionHasAnimation(void *view, int32_t property);
