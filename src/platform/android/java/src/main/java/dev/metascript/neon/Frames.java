package dev.metascript.neon;

import android.view.Choreographer;

public final class Frames implements Choreographer.FrameCallback {
	private static final Frames INSTANCE = new Frames();

	private Frames() {}

	public static void request() {
		Choreographer.getInstance().postFrameCallback(INSTANCE);
	}

	@Override public void doFrame(long frameTimeNanos) {
		frame(frameTimeNanos);
	}

	private static native void frame(long frameTimeNanos);
}
