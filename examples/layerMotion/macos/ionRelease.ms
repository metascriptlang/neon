// Two handed tracks held by a controlled clock resume on Core Animation's own clock when the wall takes over.
//   msc build examples/layerMotion/macos/ionRelease.ms --output=out/macosIonRelease
//   out/macosIonRelease    prints each assertion and exits with the failure count (examples/layerMotion/release.ms)

import { runNativeWindow, nativeWindowOptions } from "../../../src/platform/macos/ion";
import { MotionRelease } from "../release";
import { exit } from "std/process";

const options = nativeWindowOptions("Neon release on Core Animation", 400, 200);
options.topmost = true;
exit(runNativeWindow(options, MotionRelease, null));
