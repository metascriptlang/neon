#include <windows.h>
#include <d3d11.h>
#include <d2d1_1.h>
#include <dxgi1_2.h>
#include <wrl/client.h>
#include <cstdint>
#include <cstdio>
#include <vector>
#include "../../src/platform/windows/gradients.h"
#include "windowsGradient.h"

using Microsoft::WRL::ComPtr;

static ComPtr<ID2D1DeviceContext> g_dc;
static ComPtr<ID2D1Bitmap1> g_target;
static int g_width, g_height;
static float g_scale;

void wgOpen(int width, int height, float scale) {
	g_scale = scale;
	g_width = (int)(width * scale);
	g_height = (int)(height * scale);
	ComPtr<ID3D11Device> device;
	must(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION, &device, nullptr, nullptr), "D3D11CreateDevice(WARP)");
	ComPtr<IDXGIDevice> dxgi;
	must(device.As(&dxgi), "IDXGIDevice");
	ComPtr<ID2D1Factory1> factory;
	must(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, __uuidof(ID2D1Factory1), nullptr, (void **)factory.GetAddressOf()), "D2D1CreateFactory");
	ComPtr<ID2D1Device> drawing;
	must(factory->CreateDevice(dxgi.Get(), &drawing), "CreateDevice");
	must(drawing->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, g_dc.ReleaseAndGetAddressOf()), "CreateDeviceContext");
	D2D1_BITMAP_PROPERTIES1 how = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_TARGET, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));
	must(g_dc->CreateBitmap(D2D1::SizeU(g_width, g_height), nullptr, 0, how, g_target.ReleaseAndGetAddressOf()), "CreateBitmap");
	g_dc->SetTarget(g_target.Get());
	g_dc->BeginDraw();
	g_dc->Clear(D2D1::ColorF(0x00ff00));
	must(g_dc->EndDraw(), "EndDraw");
}

void wgBox(const char *paints, float x, float y, float width, float height) {
	g_dc->BeginDraw();
	g_dc->SetTransform(D2D1::Matrix3x2F::Translation(x * g_scale, y * g_scale));
	fillGradients(g_dc.Get(), paints, g_scale, width * g_scale, height * g_scale);
	must(g_dc->EndDraw(), "EndDraw");
}

static std::vector<uint32_t> pixels() {
	ComPtr<ID2D1Bitmap1> copy;
	D2D1_BITMAP_PROPERTIES1 how = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_CPU_READ | D2D1_BITMAP_OPTIONS_CANNOT_DRAW, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));
	must(g_dc->CreateBitmap(D2D1::SizeU(g_width, g_height), nullptr, 0, how, &copy), "CreateBitmap");
	must(copy->CopyFromBitmap(nullptr, g_target.Get(), nullptr), "CopyFromBitmap");
	D2D1_MAPPED_RECT mapped;
	must(copy->Map(D2D1_MAP_OPTIONS_READ, &mapped), "Map");
	std::vector<uint32_t> out;
	for (int y = 0; y < g_height; y++) {
		const uint32_t *row = (const uint32_t *)(mapped.bits + y * mapped.pitch);
		out.insert(out.end(), row, row + g_width);
	}
	must(copy->Unmap(), "Unmap");
	return out;
}

int wgPixel(float x, float y) { return pixels()[(int)(y * g_scale) * g_width + (int)(x * g_scale)] & 0xffffff; }

void wgSave(const char *path) {
	std::vector<uint32_t> all = pixels();
	BITMAPFILEHEADER file = {};
	BITMAPINFOHEADER info = {};
	info.biSize = sizeof info;
	info.biWidth = g_width;
	info.biHeight = -g_height;
	info.biPlanes = 1;
	info.biBitCount = 32;
	file.bfType = 0x4d42;
	file.bfOffBits = sizeof file + sizeof info;
	file.bfSize = file.bfOffBits + (DWORD)(all.size() * 4);
	FILE *to = fopen(path, "wb");
	if (!to) must(E_FAIL, path);
	fwrite(&file, sizeof file, 1, to);
	fwrite(&info, sizeof info, 1, to);
	fwrite(all.data(), 4, all.size(), to);
	fclose(to);
}
