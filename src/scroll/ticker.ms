// Flutter's Ticker (scheduler/ticker.dart @f101991): once started it calls onTick every frame with the ms elapsed since
// its first frame, which reads 0.
export abstract class Ticker {
	abstract start(): void;
	abstract stop(): void;
	abstract isActive(): boolean;
}

export abstract class TickerProvider {
	abstract createTicker(onTick: (elapsedMs: float64) => void): Ticker;
}
