export { FontFace, FaceRequest, fontWeightNumber, faceRequests } from "./fontFace";

when (raiser) {
	export { FontFaces } from "../platform/raiser/fontFaces";
} else when (js) {
	export { FontFaces } from "../platform/browser/fontFaces";
} else {
	export { DeclaredFace, FaceFile, FontFaceScope, fontFaceScope, declaringScope, familyKey, declareFaces, FontFaces } from "./fontFaceScope";
}
