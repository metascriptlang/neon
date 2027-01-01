package dev.metascript.neon;

import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.RadialGradient;
import android.graphics.Shader;

// The words of a display list (src/components/svg/scene.ms encodeScene), read in order.
final class DisplayList {
	private final String[] tokens;
	private int at;

	DisplayList(String value) {
		tokens = value.isEmpty() ? new String[0] : value.split(" ");
	}

	boolean rewind() {
		at = 0;
		return more();
	}

	boolean more() { return at < tokens.length; }

	float number() {
		return at < tokens.length ? Float.parseFloat(tokens[at++]) : 0f;
	}

	String word() {
		return at < tokens.length ? tokens[at++] : "";
	}

	static int argb(float r, float g, float b, float a) {
		return ((int)Math.round(a * 255) << 24) | ((int)r << 16) | ((int)g << 8) | (int)b;
	}

	static Matrix matrix(float a, float b, float c, float d, float e, float f) {
		Matrix m = new Matrix();
		m.setValues(new float[] { a, c, e, b, d, f, 0, 0, 1 });
		return m;
	}

	// A paint from the list: null for none, a colour, or a gradient shader in user space.
	Paint paint(Paint.Style style) {
		String kind = word();
		if ("n".equals(kind)) return null;
		Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
		p.setStyle(style);
		if ("c".equals(kind)) {
			float r = number(), g = number(), b = number(), a = number();
			p.setColor(argb(r, g, b, a));
			return p;
		}
		boolean linear = "l".equals(kind);
		Matrix space = matrix(number(), number(), number(), number(), number(), number());
		float[] coords = new float[linear ? 4 : 5];
		for (int k = 0; k < coords.length; k++) coords[k] = number();
		int count = (int)number();
		int[] colors = new int[count];
		float[] offsets = new float[count];
		for (int s = 0; s < count; s++) {
			offsets[s] = number();
			float r = number(), g = number(), b = number(), a = number();
			colors[s] = argb(r, g, b, a);
		}
		Shader shader = linear
			? new LinearGradient(coords[0], coords[1], coords[2], coords[3], colors, offsets, Shader.TileMode.CLAMP)
			: new RadialGradient(coords[0], coords[1], Math.max(coords[2], 1e-6f), colors, offsets, Shader.TileMode.CLAMP);
		shader.setLocalMatrix(space);
		p.setShader(shader);
		return p;
	}
}
