import { Row } from "./parts/row";
import { render, mockHost, mockNode, mockToString } from "../../../src/render/host";
import { HostNode } from "../../../src/render/hostTypes";

const root = mockNode("root");
render(<Row name="kept" />, mockHost(), root as unknown as HostNode);
console.log(mockToString(root));
