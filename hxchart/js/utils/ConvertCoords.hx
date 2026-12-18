package hxchart.js.utils;

import hxchart.core.coordinates.CoordinateSystem;
import hxchart.core.utils.Point;
import hxchart.js.plot.PlotRect;

/**
 * Converts between core layout coordinates and chart pixels. `convertFromCore` maps the core span
 * onto `plot`: its low corner to the plot's bottom-left, its high corner to the top-right;
 * `convertToCore` maps a pixel back into the same core span.
 */
class ConvertCoords {
	public static function convertFromCore(core:CoordinateSystem, plot:PlotRect, point:Point):Point {
		final spanX = core.end.x - core.start.x;
		final spanY = core.end.y - core.start.y;
		final x = spanX == 0 ? plot.x : plot.x + plot.width * (point.x - core.start.x) / spanX;
		final y = spanY == 0 ? plot.y + plot.height :
			plot.y + plot.height - plot.height * (point.y - core.start.y) / spanY;
		return new Point(x, y);
	}

	/**
	 * Converts a chart pixel `point` back into core coordinates, the inverse of `convertFromCore`.
	 * A degenerate plot span returns the core low corner instead of dividing by zero.
	 */
	public static function convertToCore(core:CoordinateSystem, plot:PlotRect, point:Point):Point {
		final spanX = core.end.x - core.start.x;
		final spanY = core.end.y - core.start.y;
		final x = plot.width == 0 ? core.start.x : core.start.x + (point.x - plot.x) / plot.width * spanX;
		final y = plot.height == 0 ? core.start.y : core.start.y + (plot.y + plot.height - point.y) / plot.height * spanY;
		return new Point(x, y);
	}

	/**
	 * Converts a core-space rectangle, given by its low corner (left, bottom) and its high corner
	 * (right, top), into a screen-space rectangle with a top-left origin and positive extents. The
	 * y-axis flip makes the screen top come from the core high corner.
	 */
	public static function convertRect(core:CoordinateSystem, plot:PlotRect, low:Point, high:Point):PlotRect {
		final first = convertFromCore(core, plot, low);
		final second = convertFromCore(core, plot, high);
		return {
			x: Math.min(first.x, second.x),
			y: Math.min(first.y, second.y),
			width: Math.abs(second.x - first.x),
			height: Math.abs(second.y - first.y)
		};
	}

	/**
	 * Scales a size measured against an old range onto a new range. A degenerate old range
	 * returns 0 instead of dividing by zero.
	 */
	public static function convertSize(oldMin:Float, oldMax:Float, thisMax:Float, size:Float):Float {
		if (oldMin == oldMax) {
			return 0;
		}
		return thisMax * (size - oldMin) / (oldMax - oldMin);
	}
}
