import { Project, Target } from "../../../../ion/tooling/generator/description";
import { bundlePrefix } from "../../../../ion/tooling/generator/plugins";

export const project: Project = {
	name: "NeonMotionBench",
	targets: [Target.androidApp("NeonMotionBench", "app.ms")],
	plugins: [bundlePrefix("dev.neon")],
};
