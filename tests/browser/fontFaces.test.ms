import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { FontFaces } from "../../src/render/fontFaces";
import { domHost, documentBody } from "../../src/platform/browser/dom";

test "a page that imports FontFaces starts, and mounting one names the face and why its file cannot be read" {
	let message = "";
	try {
		render(element(<FontFaces faces={[{ family: "Mono", src: "assets/mono.ttf" }]} />), domHost(), documentBody());
	} catch (e) { message = e.message; }
	assert message.includes("Mono") && message.includes("assets/mono.ttf"), message;
	assert message.includes("a web page reads no files"), message;
}
