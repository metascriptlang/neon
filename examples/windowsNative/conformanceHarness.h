#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
void cfPresent(void);
double cfClockRate(void);
double cfScreenScale(const char *title);
double cfReadEdge(const char *title, double clientX, double clientY, double spanDips);
double cfReadBlue(const char *title, double clientX, double clientY);
#ifdef __cplusplus
}
#endif
