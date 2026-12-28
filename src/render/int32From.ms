const INT32_MIN = -2147483648;
const INT32_MAX = 2147483647;

// The integer a text starts with; null for a text that starts with none, and for one an int32 does not hold.
export function int32From(text: string): int32 | null {
	const read = parseInt(text) as number;
	return read >= INT32_MIN && read <= INT32_MAX ? read as int32 : null;
}
