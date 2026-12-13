package hxchart.js.utils;

import hxchart.core.coordinates.TrailCalcs;
import hxchart.core.utils.Point;
import hxchart.js.plot.PlotRect;

/**
 * Splits a screen-space polyline into the contiguous runs that lie inside `plot`: a run ends
 * where the polyline leaves the rect and a new one starts where it re-enters, so an off-plot
 * vertex never draws a segment across the plot edge.
 */
class PolylineClip {
	/**
	 * The parts of `points` visible inside `plot`, in draw order. Each run has at least two
	 * points; a polyline with no visible segment yields an empty array.
	 */
	public static function runsWithin(points:Array<Point>, plot:PlotRect):Array<Array<Point>> {
		final runs:Array<Array<Point>> = [];
		var run:Array<Point> = [];
		for (index in 1...points.length) {
			final from = points[index - 1];
			final to = points[index];
			final clipped = TrailCalcs.clipSegmentToRect(from.x, from.y, to.x, to.y, plot.x, plot.x + plot.width, plot.y,
				plot.y + plot.height);
			if (clipped == null) {
				if (run.length > 0) {
					runs.push(run);
				}
				run = [];
				continue;
			}
			final start = new Point(clipped.ax, clipped.ay);
			final end = new Point(clipped.bx, clipped.by);
			if (run.length == 0) {
				run.push(start);
			} else {
				final last = run[run.length - 1];
				if (last.x != start.x || last.y != start.y) {
					runs.push(run);
					run = [start];
				}
			}
			run.push(end);
		}
		if (run.length > 0) {
			runs.push(run);
		}
		return runs;
	}
}
