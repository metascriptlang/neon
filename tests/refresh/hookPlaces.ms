import { createTag } from "./hookTag";

export interface Places {
	says: () => string;
}

export function createPlaces(): Places {
	const tag = createTag();
	return { says: (): string => tag() };
}

export function createNamed(this name: string): Places {
	return { says: (): string => name };
}

export function wording(): string {
	return "word";
}
