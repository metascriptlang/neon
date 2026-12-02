import { Project, Target } from "../../../../ion/tooling/generator/description";
import { bundlePrefix } from "../../../../ion/tooling/generator/plugins";

export const project: Project = {
	name: "NeonLayerRelease",
	targets: [Target.iosApp("NeonLayerRelease", "app.ms")],
	plugins: [bundlePrefix("dev.neon")],
};
