import { stateOf, stateText } from "../../src/navigation/stateText";

struct Leaf { key: string; children: Leaf[]; }
struct Kept { at: int32; on: boolean; name: string; names: string[]; leaves: Leaf[]; }

const sample: Kept = { at: 0, on: false, name: "", names: [""], leaves: [{ key: "", children: [] }] };

test "a state comes back from its text, however deep its lists go" {
	const kept: Kept = {
		at: -7, on: true, name: "Hà Nội \"1\"\n", names: ["a", ""],
		leaves: [{ key: "x", children: [{ key: "y", children: [{ key: "z", children: [] }] }] }, { key: "w", children: [] }],
	};
	const text = stateText<Kept>(kept);
	const back = stateOf<Kept>(text, sample);
	assert back !== null;
	if (back !== null) {
		assert back.at === -7 && back.on && back.name === "Hà Nội \"1\"\n" && back.names.length === 2;
		assert back.leaves[0].children[0].children[0].key === "z";
		assert stateText<Kept>(back) === text;
	}
}

test "a text that is no state of the shape is no state" {
	const whole = "\"on\":true,\"name\":\"\",\"names\":[],\"leaves\":[]}";
	assert stateOf<Kept>("{\"at\":1," + whole, sample) !== null;
	const wrong = [
		"", "{{", "5", "null", "[]", "{}",
		"{\"at\":\"1\"," + whole, "{\"at\":1.5," + whole, "{\"at\":4294967296," + whole, "{\"at\":null," + whole, "{" + whole,
		"{\"at\":1,\"on\":1,\"name\":\"\",\"names\":[],\"leaves\":[]}",
		"{\"at\":1,\"on\":true,\"name\":\"\",\"names\":[1],\"leaves\":[]}",
		"{\"at\":1,\"on\":true,\"name\":\"\",\"names\":{},\"leaves\":[]}",
		"{\"at\":1,\"on\":true,\"name\":\"\",\"names\":[],\"leaves\":[{\"key\":\"a\",\"children\":[{\"key\":2,\"children\":[]}]}]}",
		"{\"at\":1,\"on\":true,\"name\":\"\",\"names\":[],\"leaves\":[null]}",
	];
	for (const text of wrong) {
		const state = stateOf<Kept>(text, sample);
		if (state !== null) { console.log("taken for a state: " + text); }
		assert state === null;
	}
}
