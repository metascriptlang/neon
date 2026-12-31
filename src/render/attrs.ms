export interface VAttr {
	name: string;
	value: string | null;  // static value ("" when dynamic)
	isDyn: boolean;        // true → `dyn` is the live value source
	dyn: () => string | null;
}

export function attr(name: string, value: string | null): VAttr {
	return { name, value, isDyn: false, dyn: () => "" };
}

export function dynAttr(name: string, thunk: () => string | null): VAttr {
	return { name, value: "", isDyn: true, dyn: thunk };
}
