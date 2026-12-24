import { createAudioBus, createSound, createStreamingSound } from "../../src/api/sound";
import { wav } from "../api/wavFile";

const music = createAudioBus({ volume: 0.5 });
const track = createSound(wav(4800, (frame: int32): int32 => 8192), { bus: music, loop: true });
const hit = createSound(wav(48000, (frame: int32): int32 => 16384));
await track.loaded;
await hit.loaded;
track.play();
hit.play();
createStreamingSound(wav(48000, (frame: int32): int32 => 8192), { bus: music, loop: true }).play();
console.log("sounds asked for");
