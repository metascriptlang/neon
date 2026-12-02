#include <windows.h>
#include <dwmapi.h>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "conformanceHarness.h"
#include "../../src/platform/windows/handoff.h"

static double scaleOf(HWND window) { return window ? GetDpiForWindow(window) / 96.0 : 1.0; }

static bool captureRow(const char *title, double clientX, double clientY, double spanDips, std::vector<uint32_t> &row, double *scale) {
	HWND window = FindWindowA(nullptr, title);
	if (!window) return false;
	*scale = scaleOf(window);
	POINT at = {(LONG)std::floor(clientX * *scale), (LONG)std::floor(clientY * *scale)};
	ClientToScreen(window, &at);
	int width = (int)std::ceil(spanDips * *scale);
	HDC screen = GetDC(nullptr);
	HDC memory = CreateCompatibleDC(screen);
	BITMAPINFO info = {};
	info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
	info.bmiHeader.biWidth = width;
	info.bmiHeader.biHeight = -1;
	info.bmiHeader.biPlanes = 1;
	info.bmiHeader.biBitCount = 32;
	info.bmiHeader.biCompression = BI_RGB;
	void *bits = nullptr;
	HBITMAP bitmap = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
	HGDIOBJ previous = SelectObject(memory, bitmap);
	bool ok = BitBlt(memory, 0, 0, width, 1, screen, at.x, at.y, SRCCOPY) != 0;
	if (ok) row.assign((uint32_t *)bits, (uint32_t *)bits + width);
	SelectObject(memory, previous);
	DeleteObject(bitmap);
	DeleteDC(memory);
	ReleaseDC(nullptr, screen);
	return ok;
}

extern "C" void cfPresent(void) {
	niwCommit();
	DwmFlush();
	DwmFlush();
}

extern "C" double cfScreenScale(const char *title) { return scaleOf(FindWindowA(nullptr, title)); }

extern "C" double cfReadEdge(const char *title, double clientX, double clientY, double spanDips) {
	std::vector<uint32_t> row;
	double scale = 1;
	if (!captureRow(title, clientX, clientY, spanDips, row, &scale)) return NAN;
	for (size_t i = 0; i < row.size(); i++) {
		int blue = row[i] & 0xff;
		if (blue > 0) return clientX + ((double)i + 1.0 - blue / 255.0) / scale;
	}
	return NAN;
}

extern "C" double cfReadBlue(const char *title, double clientX, double clientY) {
	std::vector<uint32_t> row;
	double scale = 1;
	if (!captureRow(title, clientX, clientY, 0.5, row, &scale) || row.empty()) return NAN;
	return (row[0] & 0xff) / 255.0;
}

extern "C" double cfClockRate(void) {
	const char *at = strstr(GetCommandLineA(), "--rate=");
	return at ? atof(at + 7) : 1.0;
}
