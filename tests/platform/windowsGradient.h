#ifndef NEON_TESTS_WINDOWS_GRADIENT_H
#define NEON_TESTS_WINDOWS_GRADIENT_H
#ifdef __cplusplus
extern "C" {
#endif
// A picture in memory, drawn by Direct2D on WARP: no window and no graphics card.
void wgOpen(int width, int height, float scale);
void wgBox(const char *paints, float x, float y, float width, float height);
// 0xRRGGBB at a place in points.
int wgPixel(float x, float y);
void wgSave(const char *path);
#ifdef __cplusplus
}
#endif
#endif
