import { Project, Target } from "../../../../ion/tooling/generator/description";
import { bundlePrefix } from "../../../../ion/tooling/generator/plugins";

export const project: Project = {
	name: "NeonMotionProfile",
	targets: [Target.androidApp("NeonMotionProfile", "profile.ms")],
	plugins: [bundlePrefix("dev.neon")],
};
