import { CatalogApp } from "../../components/catalog";
import { NeonNode } from "../../../src/render/node";
import { SafeAreaView } from "../../../src/components/safeAreaView";
import { runApp } from "../../../src/platform/native/host";

runApp((): NeonNode => <SafeAreaView style={{ flex: 1, backgroundColor: "#181825" }}><CatalogApp /></SafeAreaView>);
