import { TargetPlatform } from "../../src/scroll/platform";
import { ClickSeries, grainOf } from "../../src/render/clickSeries";

function grains(platform: TargetPlatform): string {
	const names: string[] = [];
	for (let clicks: int32 = 1; clicks <= 5; clicks += 1) { names.push(grainOf(platform, clicks).toString()); }
	return names.join(" ");
}

test "quick presses in one place are counted, and a pause, a move or a drag begins again" {
	const s = new ClickSeries();
	assert s.press(10.0, 10.0, 0.0) === 1, "the first";
	s.release(10.0, 10.0, 50.0);
	assert s.press(12.0, 9.0, 340.0) === 2, "290 ms after the release";
	s.release(12.0, 9.0, 400.0);
	assert s.press(12.0, 9.0, 701.0) === 1, "301 ms is too late";
	s.release(12.0, 9.0, 710.0);
	assert s.press(30.0, 9.0, 720.0) === 1, "another place";
	s.release(60.0, 9.0, 730.0);
	assert s.press(30.0, 9.0, 740.0) === 1, "the press before was a drag";
}

test "each platform goes on in its own way past the third click" {
	assert grains(TargetPlatform.MacOS) === "Character Word Paragraph Paragraph Paragraph", grains(TargetPlatform.MacOS);
	assert grains(TargetPlatform.Windows) === "Character Word Paragraph Word Paragraph", grains(TargetPlatform.Windows);
	assert grains(TargetPlatform.Linux) === "Character Word Paragraph Character Word", grains(TargetPlatform.Linux);
}
