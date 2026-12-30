import { domHost, documentBody } from "../../src/platform/browser/dom";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { Pressable, Text, View } from "../../src/components/primitives";
import { StreamingSound, createAudioBus, createSound, createStreamingSound } from "../../src/api/sound";
import { wav } from "../api/wavFile";

extern function pageOf(unused: int32): string from "(#, location.search)";
function page(): string { return pageOf(0); }

const music = createAudioBus();
const track = createSound(wav(4800, (frame: int32): int32 => 8192), { bus: music, loop: true });
const hit = createSound(wav(96000, (frame: int32): int32 => 16384));
await track.loaded;
await hit.loaded;
track.play();
hit.play();
createSound("missing.mp3").play();

const tune = createStreamingSound(wav(48000, (frame: int32): int32 => 4096), { loop: true });
const once = createStreamingSound(wav(48000, (frame: int32): int32 => 16384));
// No two stretches of it are alike, so where it stands can be told from its sound.
const hiss = createStreamingSound(wav(288000, (frame: int32): int32 => (((frame % 1009) * (frame % 997)) % 8191) - 4096), { loop: true });
const late = (): StreamingSound => createStreamingSound(wav(48000, (frame: int32): int32 => 4096), { loop: true });
if (page() === "?late" || page() === "?hiss") { track.stop(); }
if (page() === "?stream") {
	track.stop();
	tune.play();
	once.play();
}

render(element(<View>
	<Pressable accessibilityLabel="Hit" onPress={(): void => { hit.play(); }}><Text>Hit</Text></Pressable>
	<Pressable accessibilityLabel="Quiet" onPress={(): void => { music.setVolume(0.5); }}><Text>Quiet</Text></Pressable>
	<Pressable accessibilityLabel="Pause" onPress={(): void => { tune.pause(); }}><Text>Pause</Text></Pressable>
	<Pressable accessibilityLabel="Resume" onPress={(): void => { tune.resume(); }}><Text>Resume</Text></Pressable>
	<Pressable accessibilityLabel="Once" onPress={(): void => { once.play(); once.play(); }}><Text>Once</Text></Pressable>
	<Pressable accessibilityLabel="Fade" onPress={(): void => { tune.setVolume(0, { duration: 0.2 }); }}><Text>Fade</Text></Pressable>
	<Pressable accessibilityLabel="Hiss" onPress={(): void => { hiss.play(); }}><Text>Hiss</Text></Pressable>
	<Pressable accessibilityLabel="Late" onPress={(): void => { late().play(); }}><Text>Late</Text></Pressable>
	<Pressable accessibilityLabel="Taken back" onPress={(): void => {
		const taken = late();
		taken.play();
		taken.stop();
	}}><Text>Taken back</Text></Pressable>
	<Pressable accessibilityLabel="Missing" onPress={(): void => { createStreamingSound("nowhere.mp3").play(); }}><Text>Missing</Text></Pressable>
</View>), domHost(), documentBody());
console.log("sounds asked for");
