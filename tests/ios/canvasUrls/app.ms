// A Void canvas app on iOS: notes its initial URL and each url event, and opens its own URL once it runs.
import { canvasOptions, runCanvas } from "../../../src/platform/sokol/canvas";
import { NeonNode } from "../../../src/render/hostTypes";
import { Text, Void } from "../../../src/components/primitives";
import { Linking, LinkingUrlEvent } from "../../../src/api/linking";
import { env } from "std/process";
import { appendFile } from "std/fs";
import { join } from "std/fs/path";
import { resourcePath } from "../../../../ion/src/window";

@compile("../../../../void/src/examples/iosAppEntry.m");

const LOG = `${env.get("HOME")}/Documents/urls.log`;

function note(line: string): void {
	const written = appendFile(LOG, line + "\n");
	if (!written.ok) { throw new Error(`${LOG}: ${written.error.message}`); }
}

Linking.addEventListener("url", (e: LinkingUrlEvent): void => { note(`url ${e.url}`); });

async function start(): Promise<void> {
	const initial = await Linking.getInitialURL();
	note(`initial ${initial ?? ""}`);
	if (initial !== null) { return; }
	await new Promise<void>((done: () => void): void => { setTimeout(done, 1500); });
	await Linking.openURL("neoncanvas://running/1");
	note("opened");
}

start();
runCanvas({ ...canvasOptions(390, 844), font: join(resourcePath(), "assets/font.ttf") }, (): NeonNode => <Void><Text>urls</Text></Void>);
