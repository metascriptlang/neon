import { element } from "../../src/macros/ui/element";
import { Pressable } from "../../src/components/primitives";

export const view = element(<Pressable onPress={(key: string): void => {}} />);
