export interface GltfLoad {
	pbr?: boolean;
}

export struct GltfMaterialInfo {
	index: int32;
	metallic: float32;
	emissiveTexture: boolean;
	emissiveStrength: float32;
}

export interface GltfMaterialEdit {
	index: int32;
	pbr?: boolean;
	baseTexel?: uint32;
	emissiveStrength?: float32;
}

const EDIT_WIDTH = 6;
const INFO_WIDTH = 3;

export function packEdits(edits: GltfMaterialEdit[]): number[] {
	const out: number[] = [];
	for (const edit of edits) {
		const texel = edit.baseTexel;
		const strength = edit.emissiveStrength;
		const fields: number[] = [
			edit.index as number, edit.pbr === false ? 0 : 1,
			texel === undefined ? 0 : 1, texel === undefined ? 0 : texel as number,
			strength === undefined ? 0 : 1, strength === undefined ? 0 : strength as number,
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
	}
	return out;
}

export function unpackInfos(values: number[]): GltfMaterialInfo[] {
	if (values.length % INFO_WIDTH !== 0) { throw new Error(`glTF materials: ${values.length} values is not a whole number of materials`); }
	const out: GltfMaterialInfo[] = [];
	for (let i = 0; i < values.length; i += INFO_WIDTH) {
		out.push({
			index: (i / INFO_WIDTH) as int32, metallic: values[i] as float32,
			emissiveTexture: values[i + 1] !== 0, emissiveStrength: values[i + 2] as float32,
		});
	}
	return out;
}
