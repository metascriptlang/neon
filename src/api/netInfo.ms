import { Accessor, createSignal, untrack } from "../core/signal";
import { flush } from "../core/runtime";
import { onChange } from "./subscription";
import {
	NetInfoState, listenNetInfo, netInfoServices, netInfoServicesGeneration,
} from "./netInfoServices";

when (js && !server) {
	import { browserNetInfoServices as platform } from "../platform/browser/netInfo";
} else when (!raiser && ((ios && !neonSwiftUI) || android)) {
	import { nativeNetInfoServices as platform } from "../platform/native/netInfo";
} else {
	import type { NetInfoServices } from "./netInfoServices";
	const platform: NetInfoServices | null = null;
}

export { NetInfoDetails, NetInfoState, NetInfoStateType } from "./netInfoServices";

export type NetInfoChangeHandler = (state: NetInfoState) => void;
export type NetInfoUnsubscribe = () => void;

const UNKNOWN: NetInfoState = { type: "unknown", isConnected: null, isInternetReachable: null, details: null };

let watchedBy: int32 | null = null;

function watch(api: string): void {
	const services = netInfoServices(platform, api);
	if (watchedBy === netInfoServicesGeneration()) { return; }
	watchedBy = netInfoServicesGeneration();
	listenNetInfo(publishNetInfo);
	services.watchNetInfo();
}

function sameFlag(a: boolean | null, b: boolean | null): boolean {
	if (a === null || b === null) { return a === null && b === null; }
	return a === b;
}

function expensive(state: NetInfoState): boolean {
	const details = state.details;
	return details !== null && details.isConnectionExpensive;
}

function same(a: NetInfoState, b: NetInfoState): boolean {
	const aType: string = a.type;
	const bType: string = b.type;
	return aType === bType && sameFlag(a.isConnected, b.isConnected) &&
		sameFlag(a.isInternetReachable, b.isInternetReachable) && expensive(a) === expensive(b) &&
		(a.details === null) === (b.details === null);
}

const [current, setCurrent] = createSignal<NetInfoState>(UNKNOWN, { equals: same, ownedWrite: true });

export class NetInfo {
	static async fetch(): Promise<NetInfoState> {
		watch("NetInfo.fetch");
		netInfoServices(platform, "NetInfo.fetch").refreshNetInfo();
		return untrack(current);
	}

	static async refresh(): Promise<NetInfoState> {
		return await NetInfo.fetch();
	}

	static addEventListener(listener: NetInfoChangeHandler): NetInfoUnsubscribe {
		watch("NetInfo.addEventListener");
		const subscription = onChange(current, listener);
		listener(untrack(current));
		return subscription.remove;
	}
}

export function useNetInfo(): Accessor<NetInfoState> {
	watch("useNetInfo");
	return current;
}

export function publishNetInfo(next: NetInfoState): void {
	flush((): void => {
		setCurrent(next);
	});
}
