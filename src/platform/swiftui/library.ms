// The SwiftUI host behind src/platform/native, in place of UIKit and AppKit under -d:neonSwiftUI: glue.m holds the
// program's handlers and event loop, and the Swift files draw. build.sh compiles those while msc compiles the app.
import { exec } from "std/process";
import { expansionFile } from "std/meta";
import { dirname } from "std/fs/path";

when (neonSwiftUI && !testBuild) {
	const swift = @comptime {
		const built = exec("sh '" + dirname(expansionFile()) + "/build.sh'");
		if (!built.ok) { throw new Error("the Swift files of the SwiftUI host do not compile: " + built.error.message); }
		return built.value.trim();
	};
	@passL(swift);
	@compile("./glue.m", "-fobjc-arc");
	@compile("./foreign.m", "-fobjc-arc");
	@compile("./input.m", "-fobjc-arc");
	when (ios) {
		@compile("../ios/css.m", "-fobjc-arc");
		@compile("../ios/layerTracks.m", "-fobjc-arc");
	}
	@compile("../apple/fontFace.m", "-fobjc-arc");
	@compile("../apple/svg.m", "-fobjc-arc");
	@passL("-framework Foundation");
	@passL("-framework CoreText");
}
