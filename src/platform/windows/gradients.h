#pragma once
#include <d2d1_1.h>
#include <wrl/client.h>
#include <sstream>
#include <string>
#include <vector>
#include "must.h"

// Fills a box of width x height pixels with the paints of src/render/gradient.ms (gradientPaints), in points, the lowest first.
inline void fillGradients(ID2D1DeviceContext *dc, const std::string &paints, float scale, float width, float height) {
	std::istringstream in(paints);
	std::string kind;
	while (in >> kind) {
		bool linear = kind == "l";
		float m[6], c[5];
		size_t count;
		for (float &n : m) in >> n;
		for (int i = 0; i < (linear ? 4 : 5); i++) in >> c[i];
		in >> count;
		std::vector<D2D1_GRADIENT_STOP> stops(count);
		for (D2D1_GRADIENT_STOP &stop : stops) {
			in >> stop.position >> stop.color.r >> stop.color.g >> stop.color.b >> stop.color.a;
			stop.color.r /= 255.0f;
			stop.color.g /= 255.0f;
			stop.color.b /= 255.0f;
		}
		ID2D1RenderTarget *target = dc;
		Microsoft::WRL::ComPtr<ID2D1GradientStopCollection> ramp;
		must(target->CreateGradientStopCollection(stops.data(), (UINT32)count, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &ramp), "CreateGradientStopCollection");
		D2D1_BRUSH_PROPERTIES space = D2D1::BrushProperties(1.0f, D2D1::Matrix3x2F(m[0], m[1], m[2], m[3], m[4], m[5]) * D2D1::Matrix3x2F::Scale(scale, scale));
		Microsoft::WRL::ComPtr<ID2D1Brush> brush;
		if (linear) {
			Microsoft::WRL::ComPtr<ID2D1LinearGradientBrush> made;
			must(target->CreateLinearGradientBrush(D2D1::LinearGradientBrushProperties(D2D1::Point2F(c[0], c[1]), D2D1::Point2F(c[2], c[3])), space, ramp.Get(), &made), "CreateLinearGradientBrush");
			brush = made;
		} else {
			Microsoft::WRL::ComPtr<ID2D1RadialGradientBrush> made;
			must(target->CreateRadialGradientBrush(D2D1::RadialGradientBrushProperties(D2D1::Point2F(c[0], c[1]), D2D1::Point2F(0, 0), c[2], c[2]), space, ramp.Get(), &made), "CreateRadialGradientBrush");
			brush = made;
		}
		dc->FillRectangle(D2D1::RectF(0, 0, width, height), brush.Get());
	}
}
