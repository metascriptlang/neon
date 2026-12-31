import { element } from "../../src/macros/ui/element";
import { TextInput } from "../../src/components/primitives";

export const view = element(<TextInput onChangeText={(n: number): void => {}} />);
