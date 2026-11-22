import { setFrameDriver } from "../../src/animation/frame";

let time = 0;
setFrameDriver({
	now: (): number => time,
	schedule: (fire: (target: number) => void): void => { fire(time); },
});
