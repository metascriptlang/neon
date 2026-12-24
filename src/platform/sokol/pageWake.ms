@compile("./pageWake.c");
import { neonWatchPage } from "./pageWake.h";

let onTap: () => void = (): void => {};
let onHidden: (hidden: boolean) => void = (hidden: boolean): void => {};

@exportName("neonPageTapped")
export function pageTapped(): void { onTap(); }

@exportName("neonPageHidden")
export function pageHidden(hidden: int32): void { onHidden(hidden !== 0); }

export function watchPage(tapped: () => void, hidden: (hidden: boolean) => void): boolean {
	onTap = tapped;
	onHidden = hidden;
	return neonWatchPage() !== 0;
}
