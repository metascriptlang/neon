import { element } from "../../src/macros/ui/element";
import { Text } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { NeonNode } from "../../src/render/hostTypes";

export const captioned: NeonNode = element(<Image source={{ uri: "a.png" }}><Text>caption</Text></Image>);
