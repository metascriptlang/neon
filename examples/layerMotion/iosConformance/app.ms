import { MotionConformance } from "../conformance";
import { StyleSheet } from "../../../src/api/styleSheet";
import { NeonNode } from "../../../src/render/hostTypes";
import { runApp } from "../../../src/platform/native/host";

const lineAtLoad = StyleSheet.hairlineWidth;

runApp((): NeonNode => {
	const agree = lineAtLoad === StyleSheet.hairlineWidth;
	console.log(`${agree ? "PASS" : "FAIL"} a hairline read while the file loads: ${lineAtLoad}, and ${StyleSheet.hairlineWidth} once the app runs`);
	return MotionConformance();
});
