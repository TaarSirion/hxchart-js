package hxchart.js.utils;

import hxchart.core.coordinates.CoordinateSystem;
import hxchart.core.utils.Point;
import hxchart.js.plot.PlotRect;

/**
 * Converts core layout coordinates into chart pixels. `convertFromCore` maps the core span
 * onto `plot`: its low corner to the plot's bottom-left, its high corner to the top-right.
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
