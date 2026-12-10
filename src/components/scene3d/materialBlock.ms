import { MATERIAL_UNIFORM_LENGTH, MATERIAL_COLOR } from "../../../../void/src/void3d/materialBlock";

export function whiteMaterialBlock(length: int32 = MATERIAL_UNIFORM_LENGTH): Vec<float32> {
	let values: Vec<float32> = new Array(length);
	for (let i: int32 = 0; i < 4; i += 1) { values[MATERIAL_COLOR + i] = 1.0; }
	return values;
}
