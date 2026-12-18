export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

extern function hostAnswer(): int32 from "test.hostAnswer";

export function answer(): int32 {
	return hostAnswer() + 1;
}
