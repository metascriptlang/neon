// The SwiftUI host behind src/platform/native: glue.m holds the program's handlers and event loop,
// neonHost.swift draws. An entry imports this and is built as a static library the Swift app links.

@compile("./glue.m", "-fobjc-arc");
@compile("../apple/fontFace.m", "-fobjc-arc");
@passL("-framework Foundation");
