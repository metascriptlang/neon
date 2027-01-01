package dev.metascript.neon;

import android.content.res.Resources;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import java.util.ArrayList;
import java.util.List;

// A view's background: its colour, and over it its gradients (src/render/gradient.ms gradientPaints), both with its corners.
public final class Backdrop extends GradientDrawable {
	private final List<Paint> gradients = new ArrayList<>();
	private float radius;

	static Backdrop of(View view) {
		Drawable held = view.getBackground();
		if (held instanceof Backdrop) return (Backdrop)held;
		Backdrop made = new Backdrop();
		view.setBackground(made);
		return made;
	}

	void setGradients(String paints) {
		gradients.clear();
		DisplayList list = new DisplayList(paints);
		while (list.more()) gradients.add(list.paint(Paint.Style.FILL));
		invalidateSelf();
	}

	@Override public void setCornerRadius(float value) {
		radius = value;
		super.setCornerRadius(value);
	}

	@Override public void draw(Canvas canvas) {
		super.draw(canvas);
		if (gradients.isEmpty()) return;
		float density = Resources.getSystem().getDisplayMetrics().density;
		float w = getBounds().width() / density, h = getBounds().height() / density;
		float corner = Math.min(radius / density, Math.min(w, h) / 2f);
		canvas.save();
		canvas.translate(getBounds().left, getBounds().top);
		canvas.scale(density, density);
		for (Paint paint : gradients) canvas.drawRoundRect(0, 0, w, h, corner, corner, paint);
		canvas.restore();
	}
}
