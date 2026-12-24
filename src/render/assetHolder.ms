import { Accessor, createSignal } from "../core/signal";
import { GltfLoad } from "../components/scene3d/gltfEdit";

const IMAGE_ENDINGS = [".png", ".jpg", ".jpeg", ".webp", ".ktx2"];
const MODEL_ENDINGS = [".glb", ".gltf"];
const FONT_ENDINGS = [".ttf", ".otf", ".ttc"];
const REPORT_EVERY_MS = 16;

function endsWithOne(path: string, endings: string[]): boolean {
	return endings.some((ending: string): boolean => path.toLowerCase().endsWith(ending));
}

function isModel(path: string): boolean { return endsWithOne(path, MODEL_ENDINGS); }

function isFont(path: string): boolean { return endsWithOne(path, FONT_ENDINGS); }

when (raiser) {
	extern function uiHoldAssets(): int32 from "ui.holdAssets";
	extern function uiAddAssets(holder: int32, paths: string[], pbr: boolean): void from "ui.addAssets";
	extern function uiAssetProgress(holder: int32): number[] from "ui.assetProgress";
	extern function uiAssetFailures(holder: int32): string from "ui.assetFailures";
	extern function uiReleaseAssets(holder: int32): void from "ui.releaseAssets";

	// The host loads for a guest, because the entries its scenes and Images take are the host's.
	export class Loads {
		private key: int32 = uiHoldAssets();
		add(paths: string[], pbr: boolean): void { uiAddAssets(this.key, paths, pbr); }
		progress(): number { return uiAssetProgress(this.key)[0]; }
		pending(): boolean { return uiAssetProgress(this.key)[1] === 1; }
		undrawable(): boolean { return uiAssetProgress(this.key)[2] === 1; }
		failures(): string[] {
			const said = uiAssetFailures(this.key);
			return said === "" ? [] : said.split("\n");
		}
		release(): void { uiReleaseAssets(this.key); }
	}

	export function ownLoads(): Loads { return new Loads(); }
} else {
	import { getOwner } from "../core/runtime";
	import { useContext } from "./context";
	import { AssetUrl, assetUrlScope } from "./assetScope";
	import { LoadEntry, LoadGroup, LoadState } from "../../../void/src/loader/load";
	import { loadFont } from "../../../void/src/void2d/fontLoad";
	import { prefetchImages } from "../../../void/src/assets/imageLoad";
	import { GltfEntry, prefetchGltfFiles } from "../../../void/src/void3d/gltfLoad";
	import { GltfMaterialImport } from "../../../void/src/void3d/gltf";

	export class Loads {
		private urls: AssetUrl;
		private group: LoadGroup = new LoadGroup("an asset holder");
		constructor(urls: AssetUrl) { this.urls = urls; }
		add(paths: string[], pbr: boolean): void {
			const images: string[] = [];
			const models: string[] = [];
			for (const path of paths) {
				if (isFont(path)) { this.group.add(loadFont(this.urls(path))); }
				else { (isModel(path) ? models : images).push(this.urls(path)); }
			}
			for (const entry of prefetchImages(images)) { this.group.add(entry); }
			for (const entry of prefetchGltfFiles(models, pbr ? GltfMaterialImport.Pbr : GltfMaterialImport.Legacy)) { this.group.add(entry); }
		}
		progress(): number { return this.group.progress(); }
		pending(): boolean { return this.group.loadState() === LoadState.Pending; }
		// Whether an entry failed with nothing to draw; a model whose image failed still draws.
		undrawable(): boolean {
			return this.group.failures().some((entry: LoadEntry): boolean => !(entry instanceof GltfEntry && (entry as GltfEntry).data !== null));
		}
		failures(): string[] { return this.group.failures().map((entry: LoadEntry): string => `${entry.url}: ${entry.error}`); }
		release(): void { this.group.letGo(); }
	}

	export function ownLoads(): Loads {
		return new Loads(getOwner() === null ? (path: string): string => path : useContext(assetUrlScope));
	}
}

function load(loads: Loads, paths: string[], how: GltfLoad): void {
	for (const path of paths) {
		if (!isModel(path) && !isFont(path) && !endsWithOne(path, IMAGE_ENDINGS)) {
			throw new Error(`preloadAssets: "${path}" is not a PNG, JPEG, WebP or KTX2 image, a glTF model or a TrueType or OpenType font, the assets that load ahead`);
		}
	}
	loads.add(paths, how.pbr === true);
}

// Assets loaded ahead and kept loaded until `release`, whatever mounts or unmounts meanwhile: a useTexture or an <Image>
// of a held path takes it at once, as a face of <FontFaces> does, and a useGltf that names the same `pbr`. `ready` is true once none is loading, a failed one included, which `failures` names.
export class AssetHolder {
	progress: Accessor<number>;
	ready: Accessor<boolean>;
	private loads: Loads;
	private setProgress: (value: number) => void;
	private setReady: (value: boolean) => void;
	private released: boolean = false;
	private watching: boolean = false;

	constructor(loads: Loads) {
		const [progress, setProgress] = createSignal<number>(loads.progress(), { ownedWrite: true });
		const [ready, setReady] = createSignal<boolean>(!loads.pending(), { ownedWrite: true });
		this.loads = loads;
		this.progress = progress;
		this.ready = ready;
		this.setProgress = (value: number): void => { setProgress(value); };
		this.setReady = (value: boolean): void => { setReady(value); };
		this.report();
	}

	add(paths: string[], how: GltfLoad = {}): void {
		if (this.released) { throw new Error("AssetHolder.add: the holder was released"); }
		load(this.loads, paths, how);
		this.report();
	}

	failures(): string[] { return this.released ? [] : this.loads.failures(); }

	release(): void {
		if (this.released) { return; }
		this.released = true;
		this.loads.release();
	}

	private report(): void {
		const pending = this.loads.pending();
		this.setProgress(this.loads.progress());
		this.setReady(!pending);
		if (!pending || this.watching) { return; }
		this.watching = true;
		setTimeout((): void => {
			this.watching = false;
			if (!this.released) { this.report(); }
		}, REPORT_EVERY_MS);
	}
}

export function createAssetHolder(): AssetHolder { return new AssetHolder(ownLoads()); }

export function preloadAssets(paths: string[], how: GltfLoad = {}): AssetHolder {
	const loads = ownLoads();
	load(loads, paths, how);
	return new AssetHolder(loads);
}
