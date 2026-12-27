import { fileFrom } from "../../src/macros/projectFile";

test "a file is named as its project names it, wherever the project lies" {
	assert fileFrom("/one/app", "/one/app/src/app.ms") === "src/app.ms", fileFrom("/one/app", "/one/app/src/app.ms");
	assert fileFrom("/one/app", "/one/app/app.ms") === "app.ms", fileFrom("/one/app", "/one/app/app.ms");
	assert fileFrom("/one/app", "/one/neon/src/a.ms") === "../neon/src/a.ms", fileFrom("/one/app", "/one/neon/src/a.ms");
	assert fileFrom("/one/app", "/one/application/a.ms") === "../application/a.ms", fileFrom("/one/app", "/one/application/a.ms");
	assert fileFrom("C:\\one\\app", "C:\\one\\neon\\src\\a.ms") === "../neon/src/a.ms", fileFrom("C:\\one\\app", "C:\\one\\neon\\src\\a.ms");
}

test "a file keeps its whole path on another drive than the project, and in a program without a build.ms" {
	assert fileFrom("C:/one/app", "D:/neon/src/a.ms") === "D:/neon/src/a.ms", fileFrom("C:/one/app", "D:/neon/src/a.ms");
	assert fileFrom("", "/one/app/src/app.ms") === "/one/app/src/app.ms", fileFrom("", "/one/app/src/app.ms");
}
