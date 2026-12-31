import { exit } from "std/process";
import { nativeWindowOptions, runNativeWindow } from "../../src/platform/macos/ion";
import { Rows } from "./rows";

const options = nativeWindowOptions("Neon hosts", 402, 874);
options.topmost = true;
exit(runNativeWindow(options, Rows, null));
