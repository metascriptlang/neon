import { accessor } from "../../core/signal";
import { useContext } from "../../render/context";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { FontFace, faceRequests } from "../../render/fontFace";
import { guestFaceScope, declareGuestFaces } from "./guest";

export function FontFaces(props: { faces: FontFace[]; children?: NeonNode | null }): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = declareGuestFaces(parent, faceRequests(props.faces), useContext(guestFaceScope));
		const kids = props.children;
		guestFaceScope.provider({
			value: accessor((): int32 => scope),
			children: kids === null ? (h: Host, p: HostNode, b: HostNode | null): void => {} : kids as NeonNode,
		})(host, parent, before);
	};
}
