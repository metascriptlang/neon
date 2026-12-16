import { MeshMaterial } from "./material";
import { Accessor, untrack } from "../../core/signal";
import { createMemo } from "../../core/memo";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { MaterialId } from "../../../../void/src/void3d/draw";
import { NO_TEXTURE, TextureId } from "../../../../void/src/void3d/texture";
import { MaterialDescription, onlyUniformsDiffer } from "../../../../void/src/void3d/materialDescription";
import {
	DescribedMaterial, addDescribedMaterial, writeDescribedUniforms, releaseDescribedMaterial,
} from "../../../../void/src/void3d/describedMaterial";
import { requireScene } from "./core";
import { useTexture } from "./assets";

export function describedMaterial(description: Accessor<MaterialDescription>): MeshMaterial {
	const state = requireScene("describedMaterial").state;
	const context = state.handle.context;
	let last: MaterialDescription | null = null;
	let generation: int32 = 0;
	const shape = createMemo<int32>((prev: int32 | null): int32 => {
		const next = description();
		if (last === null || !onlyUniformsDiffer(last as MaterialDescription, next)) { generation = generation + 1; }
		last = next;
		return generation;
	});
	let held: DescribedMaterial | null = null;
	const material = createMemo<MaterialId>((prev: MaterialId | null): MaterialId => {
		shape();
		const desc = untrack<MaterialDescription>(description);
		const path = desc.texture;
		const texture: TextureId = path === null ? NO_TEXTURE : useTexture(path as string, { filter: desc.filter, wrap: desc.wrap })();
		const made = addDescribedMaterial(context, desc, texture);
		if (!made.ok) { throw new Error(`describedMaterial: ${made.error}`); }
		const own = made.value;
		held = own;
		onCleanup((): void => {
			const released = releaseDescribedMaterial(context, own);
			if (!released.ok) { throw new Error(`describedMaterial: ${released.error}`); }
			state.invalidate();
		});
		return own.material;
	});
	createRenderEffect<MaterialDescription>(
		(prev: MaterialDescription | null): MaterialDescription => {
			material();
			return description();
		},
		(next: MaterialDescription, prev: MaterialDescription | null): Cleanup | null => {
			if (prev === null || held === null) { return null; }
			const written = writeDescribedUniforms(context, held as DescribedMaterial, next);
			if (!written.ok) { throw new Error(`describedMaterial: ${written.error}`); }
			state.invalidate();
			return null;
		},
	);
	return material;
}
