import { Project, Target } from "../../../../ion/tooling/generator/description";
import { bundlePrefix } from "../../../../ion/tooling/generator/plugins";

export const project: Project = {
	name: "NeonAndroidConformance",
	targets: [Target.androidApp("NeonAndroidConformance", "app.ms")],
	plugins: [bundlePrefix("dev.neon")],
};
