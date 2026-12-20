when (macos) {
	import "../native/loop.h";
	@compile("./bridge.m", "-fobjc-arc");
	@passL("-framework Cocoa");
	@passL("-framework QuartzCore");
}
