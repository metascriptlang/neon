// Handed tracks held by a controlled clock resume on Core Animation's own clock when the wall takes over.
//   msc build examples/macosNative/ionRelease.ms --output=out/macosIonRelease
//   out/macosIonRelease    prints each assertion and exits with the failure count (examples/layerMotion/release.ms):
//                          release with the wall ahead and behind, repeat and yoyo, a spring, a late player and
//                          layer, and a view detached or a player disposed during the hold

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { MotionRelease } from "../layerMotion/release";
import { exit } from "std/process";

const options = nativeWindowOptions("Neon release on Core Animation", 400, 200);
options.topmost = true;
exit(runNativeWindow(options, MotionRelease, null));
