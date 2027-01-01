import { Counter } from "../components/counter";
import { NeonNode } from "../../src/render/node";
import { SafeAreaView } from "../../src/components/safeAreaView";
import { runApp } from "../../src/platform/native/host";

runApp((): NeonNode => <SafeAreaView style={{ flex: 1 }}><Counter /></SafeAreaView>);
