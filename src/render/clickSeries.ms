import { TargetPlatform } from "../scroll/platform";

// How long after a release the next press still counts on (kDoubleTapTimeout, gestures/constants.dart:35 @f101991).
const NEXT_CLICK_MS = 300.0;
// How far from it, in logical pixels: Windows' SM_CXDOUBLECLK.
const SAME_PLACE = 4.0;

// What a press selects by, and a drag from it.
export enum SelectionGrain {
	Character,
	Word,
	Paragraph,
}

// Past the third click macOS stays, Windows goes between word and paragraph, and the others begin again
// (_getEffectiveConsecutiveTapCount, widgets/text_selection.dart @f101991).
export function grainOf(platform: TargetPlatform, clicks: int32): SelectionGrain {
	const count: int32 = match (platform) {
		TargetPlatform.MacOS | TargetPlatform.IOS => Math.min(clicks, 3),
		TargetPlatform.Windows => clicks < 2 ? clicks : 2 + clicks % 2,
		TargetPlatform.Linux | TargetPlatform.Android => (clicks - 1) % 3 + 1,
	};
	return count === 1
		? SelectionGrain.Character
		: count === 2 ? SelectionGrain.Word : SelectionGrain.Paragraph;
}

// Counts the presses that follow each other in one place.
export class ClickSeries {
	private x: float32 = 0.0;
	private y: float32 = 0.0;
	private clicks: int32 = 0;
	private releasedAt: number | null = null;

	press(x: float32, y: float32, now: number): int32 {
		const follows = this.releasedAt !== null
			&& now - (this.releasedAt as number) <= NEXT_CLICK_MS
			&& this.near(x, y);
		this.clicks = follows ? this.clicks + 1 : 1;
		this.x = x;
		this.y = y;
		this.releasedAt = null;
		return this.clicks;
	}

	// A press that ends elsewhere was a drag, and the next one begins a series.
	release(x: float32, y: float32, now: number): void {
		this.releasedAt = this.near(x, y) ? now : null;
	}

	private near(x: float32, y: float32): boolean {
		return Math.abs(x - this.x) <= SAME_PLACE && Math.abs(y - this.y) <= SAME_PLACE;
	}
}
