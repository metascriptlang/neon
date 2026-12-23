import { Vec3, Quat, vec3, identityQuat } from "../../../../void/src/math/math3d";

export interface GltfLoad {
	pbr?: boolean;
}

export struct GltfMaterialInfo {
	index: int32;
	metallic: float32;
	emissiveTexture: boolean;
	emissiveStrength: float32;
	baseTexture: boolean;
}

export interface GltfMaterialEdit {
	index: int32;
	pbr?: boolean;
	baseTexel?: uint32;
	emissiveStrength?: float32;
	unlit?: boolean;
}

export interface GltfNodeEdit {
	name: string;
	castShadows?: boolean;
	receiveShadows?: boolean;
	renderOrder?: int32;
	position?: Vec3;
	rotation?: Quat;
	scale?: Vec3;
}

const EDIT_WIDTH = 8;
const NODE_WIDTH = 14;
const CAST = 1;
const RECEIVE = 2;
const POSITION = 4;
const ROTATION = 8;
const SCALE = 16;
const ORDER = 32;
const NAME_SEPARATOR = "\n";
const INFO_WIDTH = 4;

export function packEdits(edits: GltfMaterialEdit[]): number[] {
	const out: number[] = [];
	for (const edit of edits) {
		const texel = edit.baseTexel;
		const strength = edit.emissiveStrength;
		const unlit = edit.unlit;
		const fields: number[] = [
			edit.index as number, edit.pbr === false ? 0 : 1,
			texel === undefined ? 0 : 1, texel === undefined ? 0 : texel as number,
			strength === undefined ? 0 : 1, strength === undefined ? 0 : strength as number,
			unlit === undefined ? 0 : 1, unlit === true ? 1 : 0,
		];
		for (const field of fields) { out.push(field); }
	}
	return out;
}

export function unpackEdits(values: number[]): GltfMaterialEdit[] {
	if (values.length % EDIT_WIDTH !== 0) { throw new Error(`glTF edits: ${values.length} values is not a whole number of edits`); }
	const out: GltfMaterialEdit[] = [];
	for (let i = 0; i < values.length; i += EDIT_WIDTH) {
		const edit: GltfMaterialEdit = { index: values[i] as int32, pbr: values[i + 1] !== 0 };
		if (values[i + 2] !== 0) { edit.baseTexel = values[i + 3] as uint32; }
		if (values[i + 4] !== 0) { edit.emissiveStrength = values[i + 5] as float32; }
		if (values[i + 6] !== 0) { edit.unlit = values[i + 7] !== 0; }
		out.push(edit);
	}
	return out;
}

export function packInfos(infos: GltfMaterialInfo[]): number[] {
	const out: number[] = [];
	for (const info of infos) {
		out.push(info.metallic as number);
		out.push(info.emissiveTexture ? 1 : 0);
		out.push(info.emissiveStrength as number);
		out.push(info.baseTexture ? 1 : 0);
	}
	return out;
}

export function unpackInfos(values: number[]): GltfMaterialInfo[] {
	if (values.length % INFO_WIDTH !== 0) { throw new Error(`glTF materials: ${values.length} values is not a whole number of materials`); }
	const out: GltfMaterialInfo[] = [];
	for (let i = 0; i < values.length; i += INFO_WIDTH) {
		out.push({
			index: (i / INFO_WIDTH) as int32, metallic: values[i] as float32,
			emissiveTexture: values[i + 1] !== 0, emissiveStrength: values[i + 2] as float32, baseTexture: values[i + 3] !== 0,
		});
	}
	return out;
}

export function packNodeNames(edits: GltfNodeEdit[]): string {
	return edits.map((edit: GltfNodeEdit): string => {
		if (edit.name.includes(NAME_SEPARATOR)) { throw new Error(`Gltf nodes: the name ${JSON.stringify(edit.name)} holds a line break`); }
		return edit.name;
	}).join(NAME_SEPARATOR);
}

export function packNodes(edits: GltfNodeEdit[]): number[] {
	const out: number[] = [];
	for (const edit of edits) {
		const p = edit.position ?? vec3(0, 0, 0);
		const r = edit.rotation ?? identityQuat();
		const s = edit.scale ?? vec3(1, 1, 1);
		const mask = (edit.castShadows === undefined ? 0 : CAST) | (edit.receiveShadows === undefined ? 0 : RECEIVE) |
			(edit.position === undefined ? 0 : POSITION) | (edit.rotation === undefined ? 0 : ROTATION) | (edit.scale === undefined ? 0 : SCALE) |
			(edit.renderOrder === undefined ? 0 : ORDER);
		const fields: number[] = [
			mask, edit.castShadows === true ? 1 : 0, edit.receiveShadows === true ? 1 : 0,
			p.x, p.y, p.z, r.x, r.y, r.z, r.w, s.x, s.y, s.z, (edit.renderOrder ?? 0) as number,
		];
		for (const field of fields) { out.push(field); }
	}
	return out;
}

export function unpackNodes(names: string, values: number[]): GltfNodeEdit[] {
	const list = names === "" ? [] : names.split(NAME_SEPARATOR);
	if (values.length !== list.length * NODE_WIDTH) {
		throw new Error(`Gltf nodes: ${values.length} values do not hold the ${list.length} named nodes`);
	}
	const out: GltfNodeEdit[] = [];
	for (let i = 0; i < list.length; i++) {
		const at = i * NODE_WIDTH;
		const mask = values[at] as int32;
		const edit: GltfNodeEdit = { name: list[i] };
		if ((mask & CAST) !== 0) { edit.castShadows = values[at + 1] !== 0; }
		if ((mask & RECEIVE) !== 0) { edit.receiveShadows = values[at + 2] !== 0; }
		if ((mask & POSITION) !== 0) { edit.position = vec3(values[at + 3] as float32, values[at + 4] as float32, values[at + 5] as float32); }
		if ((mask & ROTATION) !== 0) {
			edit.rotation = { x: values[at + 6] as float32, y: values[at + 7] as float32, z: values[at + 8] as float32, w: values[at + 9] as float32 };
		}
		if ((mask & SCALE) !== 0) { edit.scale = vec3(values[at + 10] as float32, values[at + 11] as float32, values[at + 12] as float32); }
		if ((mask & ORDER) !== 0) { edit.renderOrder = values[at + 13] as int32; }
		out.push(edit);
	}
	return out;
}
