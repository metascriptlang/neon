import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { refreshDependency } from "../../src/render/refresh";
import { Places, createPlaces, createNamed, wording } from "./hookPlaces";
import { thisFile } from "./here";

let ran: string[] = [];

function placesByHelper(): Places { return createPlaces(); }

function Direct(): NeonNode {
	ran.push("Direct");
	const places = createPlaces();
	return <p>{places.says()}</p>;
}

function Helped(): NeonNode {
	ran.push("Helped");
	const places = placesByHelper();
	return <p>{places.says()}</p>;
}

function Named(): NeonNode {
	ran.push("Named");
	const places = "named".createNamed();
	return <p>{places.says()}</p>;
}

function Worded(): NeonNode {
	ran.push("Worded");
	return <p>{wording()}</p>;
}

function Bystander(): NeonNode {
	ran.push("Bystander");
	return <p>still</p>;
}

function Around(): NeonNode {
	ran.push("Around");
	const places = createPlaces();
	return <div><p>{places.says()}</p><Helped /></div>;
}

function besideThis(name: string): string {
	const file = thisFile().split("\\").join("/");
	return file.slice(0, file.lastIndexOf("/") + 1) + name;
}

function ranAfter(node: NeonNode, changed: string): string {
	const dispose = render(node, mockHost(), mockNode("root") as unknown as HostNode);
	ran = [];
	refreshDependency(besideThis(changed));
	dispose();
	return ran.join(" ");
}

test "an edit in a hook's file runs the components whose setup calls the hook, by name, through a helper or as an extension" {
	const got = ranAfter(<div><Direct /><Helped /><Named /><Worded /><Bystander /></div>, "hookPlaces");
	assert got === "Direct Helped Named", got;
}

test "an edit in the file of a hook that a hook calls reaches the components behind both" {
	const got = ranAfter(<div><Direct /><Helped /><Bystander /></div>, "hookTag");
	assert got === "Direct Helped", got;
}

test "a component inside another that runs again runs once" {
	const got = ranAfter(<Around />, "hookPlaces");
	assert got === "Around Helped", got;
}
