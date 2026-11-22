// FramesImages in a macOS Ion window, reading the photos from a directory instead of an app's Documents.
//   msc build bench/frames/macos/images.ms --output=out/macosFramesImages
//   out/macosFramesImages [photo directory]      logs the "frames done" and "images loads" lines
import { runNativeWindow, nativeWindowOptions } from "../../../src/platform/macos/ion";
import { NeonNode } from "../../../src/render/node";
import { FramesImages } from "../images";
import { argv } from "std/process";

const photoDir = argv.length > 1 ? argv[1] : "/private/tmp/neon-deviceab/photos";
runNativeWindow(nativeWindowOptions("Neon frames images", 480, 300), (): NeonNode => FramesImages(photoDir), null);
