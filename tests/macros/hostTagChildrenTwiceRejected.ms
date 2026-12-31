import { View, Text } from "../../src/components/primitives";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/hostTypes";
export const x: NeonNode = element(<View children={<Text>a</Text>}><Text>b</Text></View>);
