-keep class dev.metascript.neon.Touch {
	<init>(int);
	static void claim(android.view.View, boolean);
	native <methods>;
}

-keep class dev.metascript.neon.Measurement {
	public static float[] inWindow(android.view.View);
}

-keep class dev.metascript.neon.Scroll {
	*;
}

-keep class dev.metascript.neon.Input {
	*;
}

-keep class dev.metascript.neon.Props {
	*;
}

-keep class dev.metascript.neon.Environment {
	*;
}

-keep class dev.metascript.neon.Picture {
	*;
}

-keep class dev.metascript.neon.App {
	*;
}

-keep class dev.metascript.neon.SystemBars {
	*;
}

-keep class dev.metascript.neon.PermissionRequester {
	*;
}

-keep class dev.metascript.neon.CaptureRequester {
	*;
}

-keep class dev.metascript.neon.Frames {
	static void request();
	native <methods>;
}

-keep class dev.metascript.neon.Backdrop {
	<init>();
}
