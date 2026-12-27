import { place } from "./leaf";

export function spoken(this name: string): string { return name + place(); }
export function quiet(): string { return "quiet"; }
