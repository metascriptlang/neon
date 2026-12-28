const INT32_MIN = -2147483648;
const INT32_MAX = 2147483647;

// The whole part of the number a text starts with; null for a text that starts with none, and for one an int32 does not hold.
// Read as a float, since parseInt refuses an integer past 2^53 - 1 with an error.
export function int32From(text: string): int32 | null {
	const read = Math.trunc(parseFloat(text));
	return read >= INT32_MIN && read <= INT32_MAX ? read as int32 : null;
}
