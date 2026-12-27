import { define } from "std/meta";

// A file as its project names it ("src/app.ms", "../neon/src/render/context.ms"), so the same sources compiled in another
// folder give the same program. A file on another drive than the project keeps its
// whole path, and so does every file of a program without a build.ms.
export function projectFile(file: string): string {
	return fileFrom(define("projectDir"), file);
}

export function fileFrom(projectDir: string, file: string): string {
	const path = file.split("\\").join("/");
	const project = projectDir.split("\\").join("/");
	if (project == "") return path;
	const at = path.split("/");
	const root = project.split("/");
	let shared = 0;
	while (shared < root.length && shared < at.length - 1 && root[shared] == at[shared]) shared += 1;
	if (shared == 0) return path;
	let names: string[] = [];
	for (let i = shared; i < root.length; i += 1) names.push("..");
	for (let i = shared; i < at.length; i += 1) names.push(at[i]);
	return names.join("/");
}
