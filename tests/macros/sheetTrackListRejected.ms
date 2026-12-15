import { createStyles, styleOf } from "../../src/macros/ui/style";

const sheet = createStyles({
	grid: { display: "grid", gridTemplateColumns: { tracks: [{ size: { kind: "fr", value: 1.0 }, max: null }], repeat: null, repeatStart: null, repeatCount: null } },
});
console.log(sheet.grid.display);
