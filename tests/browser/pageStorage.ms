import { AsyncStorage } from "../../src/api/asyncStorage";

async function visit(): Promise<string> {
	const volume = await AsyncStorage.getItem("volume");
	const visits = parseFloat((await AsyncStorage.getItem("visits")) ?? "0") + 1;
	await AsyncStorage.setItem("visits", `${visits}`);
	if (visits === 1) { await AsyncStorage.setItem("volume", "tiếng 40%"); }
	if (visits === 3) { await AsyncStorage.removeItem("volume"); }
	const keys = (await AsyncStorage.getAllKeys()).sort((a: string, b: string): number => a < b ? -1 : 1);
	let full = "";
	if (visits === 2) {
		try { await AsyncStorage.setItem("too much", "x".repeat(6000000)); } catch (e) { full = (e as Error).message; }
	}
	return `visit ${visits}: ${volume ?? "nothing kept"}; keys ${keys.join(",")}; ${full}`;
}

console.log(await visit());
