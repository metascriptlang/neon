when (macos && !neonSwiftUI) {
	import "../native/loop.h";
	@compile("./bridge.m", "-fobjc-arc");
	@compile("./input.m", "-fobjc-arc");
	@compile("../apple/fontFace.m", "-fobjc-arc");
	@compile("../apple/gradient.m", "-fobjc-arc");
	@passL("-framework Cocoa");
	@passL("-framework QuartzCore");
}
