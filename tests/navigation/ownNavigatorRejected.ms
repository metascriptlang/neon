import { RouteNavigator, Tabs } from "../../src/navigation/router";

const own: RouteNavigator = () => ({ kind: 0, open: Tabs().open });
console.log(own().kind);
