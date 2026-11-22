// FramesImages: the frames bench plus 8 Images whose file sources change to a fresh ~12 MP JPEG every 500 ms.
// The photos are copied into the app's Documents by out/evidence/deviceAb.sh before launch; the query makes each
// URI new so the image cache never answers. Logs how many loads arrived so a run with no decode shows.
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { homeDir } from "std/os";
import { Frames } from "./frames";

const CHANGE_MS = 500;
const REPORT_MS = 7500;

let generation: number = 0;
let loads: number = 0;
let errors: number = 0;

export function FramesImages(photoDir: string = homeDir() + "/Documents"): NeonNode {
	const [gen, setGen] = createSignal<number>(0);
	setInterval((): void => { generation += 1; setGen(generation); }, CHANGE_MS);
	setTimeout((): void => {
		console.log("images loads " + loads.toString() + " errors " + errors.toString() + " generations " + generation.toString());
	}, REPORT_MS);
	const photo = (k: number): NeonNode => element(<Image
		source={{ uri: "file://" + photoDir + "/photo" + k.toString() + ".jpg?g=" + gen().toString() }}
		style={{ width: 40, height: 40, marginRight: 4 }}
		onLoad={() => { loads += 1; }}
		onError={() => { errors += 1; }}
	/>);
	return Frames(<View style={{ flexDirection: "row", marginTop: 24 }}>
		{photo(0)}{photo(1)}{photo(2)}{photo(3)}{photo(4)}{photo(5)}{photo(6)}{photo(7)}
	</View>);
}
