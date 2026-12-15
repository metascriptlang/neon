// Flutter's scroll metrics (widgets/scroll_metrics.dart @f101991): a scroller's extents, offset and viewport.

export enum AxisDirection {
	Up,
	Right,
	Down,
	Left,
}

export enum Axis {
	Horizontal,
	Vertical,
}

export function axisOf(direction: AxisDirection): Axis {
	return direction === AxisDirection.Up || direction === AxisDirection.Down ? Axis.Vertical : Axis.Horizontal;
}

export function axisDirectionIsReversed(direction: AxisDirection): boolean {
	return direction === AxisDirection.Up || direction === AxisDirection.Left;
}

export struct ScrollMetrics {
	minScrollExtent: float64;
	maxScrollExtent: float64;
	pixels: float64;
	viewportDimension: float64;
	axisDirection: AxisDirection;
	devicePixelRatio: float64;
}

export function outOfRange(this m: ScrollMetrics): boolean {
	return m.pixels < m.minScrollExtent || m.pixels > m.maxScrollExtent;
}

export function atEdge(this m: ScrollMetrics): boolean {
	return m.pixels === m.minScrollExtent || m.pixels === m.maxScrollExtent;
}

export function extentBefore(this m: ScrollMetrics): float64 {
	return Math.max(m.pixels - m.minScrollExtent, 0.0);
}

export function extentInside(this m: ScrollMetrics): float64 {
	return m.viewportDimension
		- Math.min(Math.max(m.minScrollExtent - m.pixels, 0.0), m.viewportDimension)
		- Math.min(Math.max(m.pixels - m.maxScrollExtent, 0.0), m.viewportDimension);
}

export function extentAfter(this m: ScrollMetrics): float64 {
	return Math.max(m.maxScrollExtent - m.pixels, 0.0);
}

export function extentTotal(this m: ScrollMetrics): float64 {
	return m.maxScrollExtent - m.minScrollExtent + m.viewportDimension;
}
