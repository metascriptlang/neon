// The plain frames bench in a macOS Ion window.
//   msc build bench/frames/macos/app.ms --output=out/macosFrames
import { runNativeWindow, nativeWindowOptions } from "../../../src/platform/macos/ion";
import { NeonNode } from "../../../src/render/node";
import { Frames } from "../frames";

runNativeWindow(nativeWindowOptions("Neon frames", 480, 300), (): NeonNode => Frames(), null);
