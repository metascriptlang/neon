import { mountGuest } from "../../src/platform/raiser/guest";
import { View, Text } from "../../src/components/primitives";
import { NeonNode } from "../../src/render/hostTypes";
import { element } from "../../src/macros/ui/element";
export { raiserDispatch, raiserDispose } from "../../src/platform/raiser/guest";

function Hello(): NeonNode { return element(<View><Text>hello</Text></View>); }
export function hello(root: int32): void { mountGuest(root, Hello); }
