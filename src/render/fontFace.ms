import { FontWeight, FontStyle } from "./style";
import { int32From } from "./int32From";

export interface FontFace {
	family: string;
	src: string;
	weight?: FontWeight | null;
	style?: FontStyle | null;
}

export interface FaceRequest {
	family: string;
	weight: int32;
	italic: boolean;
	src: string;
}

export function fontWeightNumber(w: FontWeight | null): int32 {
	if (w === null || w === "normal") { return 400; }
	if (w === "bold") { return 700; }
	const weight = int32From(w as string);
	if (weight === null) { throw new Error(`fontWeight "${w}" is not normal, bold or a number`); }
	return weight;
}

export function faceName(family: string, weight: int32, italic: boolean): string {
	return `face "${family}" ${weight} ${italic ? "italic" : "normal"}`;
}

export function unreadable(face: FaceRequest, why: string): string {
	return `FontFaces: ${faceName(face.family, face.weight, face.italic)}: src "${face.src}" cannot be read: ${why}`;
}

export function checkedFace(seen: FaceRequest[], request: FaceRequest): FaceRequest {
	const family = request.family;
	if (family.trim().length === 0) { throw new Error("FontFaces: a face has an empty family"); }
	if (family.indexOf(",") >= 0 || family.indexOf("\"") >= 0 || family.indexOf("'") >= 0 || family.indexOf("\u001f") >= 0) {
		throw new Error(`FontFaces: family "${family}" has a comma or a quote, which a fontFamily list cannot name`);
	}
	for (const other of seen) {
		if (other.family === family && other.weight === request.weight && other.italic === request.italic) {
			throw new Error(`FontFaces: ${faceName(family, request.weight, request.italic)} is declared twice`);
		}
	}
	return request;
}

export function faceRequests(faces: FontFace[]): FaceRequest[] {
	const out: FaceRequest[] = [];
	for (const face of faces) {
		out.push(checkedFace(out, {
			family: face.family, weight: fontWeightNumber(face.weight ?? null), italic: (face.style ?? null) === "italic", src: face.src,
		}));
	}
	return out;
}
