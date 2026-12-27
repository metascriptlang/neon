import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { refreshDependency } from "../../src/render/refresh";
import { SILENCE, duelPace } from "./chain/duel";
import { other } from "./chain/leaf";
import { tempo, perRow, place, other as another } from "./chain/all";
import { quiet } from "./chain/spoken";
import { thisFile } from "./here";

let ran: string[] = [];

function shown(name: string, text: string): NeonNode {
	ran.push(name);
	return <p>{text}</p>;
}

function Constant(): NeonNode { const said = SILENCE; return shown("Constant", said); }
function Pace(): NeonNode { const said = duelPace(); return shown("Pace", said); }
function Other(): NeonNode { const said = other(); return shown("Other", said); }
function Tempo(): NeonNode { const said = tempo(); return shown("Tempo", said); }
function PerRow(): NeonNode { const said = perRow(); return shown("PerRow", said); }
function PlaceOfAll(): NeonNode { const said = place(); return shown("PlaceOfAll", said); }
function OtherOfAll(): NeonNode { const said = another(); return shown("OtherOfAll", said); }
function Quiet(): NeonNode { const said = quiet(); return shown("Quiet", said); }

function ranAfter(node: NeonNode, changed: string, name: string = ""): string {
	const file = thisFile().split("\\").join("/");
	const dispose = render(node, mockHost(), mockNode("root") as unknown as HostNode);
	ran = [];
	refreshDependency(file.slice(0, file.lastIndexOf("/") + 1) + "chain/" + changed, name);
	dispose();
	return ran.sort().join(" ");
}

test "a changed function reaches the components that read it through other modules, and not those that read something else there" {
	const got = ranAfter(<div><Constant /><Pace /><Other /></div>, "leaf", "place");
	assert got === "Pace", got;
}

test "a module changed as a whole reaches what reads any name of it, and still not what reads beside those" {
	const got = ranAfter(<div><Constant /><Pace /><Other /></div>, "leaf");
	assert got === "Other Pace", got;
}

test "a change goes on through a file that only exports others' names, under the name it gives them" {
	const got = ranAfter(<div><Tempo /><PerRow /><PlaceOfAll /><OtherOfAll /></div>, "leaf", "place");
	assert got === "PlaceOfAll Tempo", got;
}

test "an extension function runs without being named, so a change in what it reads reaches all who read its module" {
	const got = ranAfter(<div><Quiet /><Constant /></div>, "leaf", "place");
	assert got === "Quiet", got;
}
