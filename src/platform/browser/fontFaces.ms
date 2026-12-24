import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { FontFace, faceRequests, unreadable } from "../../render/fontFace";

export function FontFaces(props: { faces: FontFace[]; children?: NeonNode | null }): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const faces = faceRequests(props.faces);
		if (faces.length > 0) { throw new Error(unreadable(faces[0], "a web page reads no files; load a font with CSS @font-face")); }
		const kids = props.children;
		if (kids !== null) { (kids as NeonNode)(host, parent, before); }
	};
}
