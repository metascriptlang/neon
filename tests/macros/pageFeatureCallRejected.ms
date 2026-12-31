import { domHost, documentBody } from "../../src/platform/browser/dom";

const page = domHost();
page.features.setStyle(documentBody(), { width: 10 });
