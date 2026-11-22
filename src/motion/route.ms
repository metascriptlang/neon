export enum MotionRoute {
	EngineFollowing,
	Evaluator,
	NotParticipating,
}

export struct TrackRoute {
	slot: string;
	property: string;
	route: MotionRoute;
	reason: string;
}
