package hxchart.js.render;

import hxchart.core.utils.Point;

/**
 * Geometry helpers implemented once on the renderer primitives. Every helper opens its own path
 * and fills or strokes it; choosing the layer stays with the caller.
 */
class Shapes {
	static final QUARTER_TURN:Float = Math.PI / 2;
	static final HALF_TURN:Float = Math.PI;
	static final THREE_QUARTER_TURN:Float = 3 * Math.PI / 2;
	static final FULL_TURN:Float = 2 * Math.PI;

	public static function rect(renderer:Renderer, x:Float, y:Float, width:Float, height:Float, color:Int, alpha:Float):Void {
		rectPath(renderer, x, y, width, height);
		renderer.fill(color, alpha);
	}

	public static function roundedRect(renderer:Renderer, x:Float, y:Float, width:Float, height:Float, radius:Float, color:Int,
			alpha:Float):Void {
		roundedRectPath(renderer, x, y, width, height, radius);
		renderer.fill(color, alpha);
	}

	/**
	 * Fills a rounded rectangle with an inset border: the border color fills the whole outline and
	 * the fill color covers the inset one, leaving a band of `borderThickness` between them. A
	 * border thickness of zero or less, or a transparent border, draws the fill alone.
	 */
	public static function borderedRoundedRect(renderer:Renderer, x:Float, y:Float, width:Float, height:Float, radius:Float,
			color:Int, alpha:Float, borderColor:Int, borderAlpha:Float, borderThickness:Float):Void {
		if (borderThickness <= 0 || borderAlpha <= 0) {
			roundedRect(renderer, x, y, width, height, radius, color, alpha);
			return;
		}
		roundedRect(renderer, x, y, width, height, radius, borderColor, borderAlpha);
		final inset = Math.min(borderThickness, Math.min(width, height) / 2);
		final innerWidth = width - 2 * inset;
		final innerHeight = height - 2 * inset;
		if (innerWidth <= 0 || innerHeight <= 0) {
			return;
		}
		roundedRect(renderer, x + inset, y + inset, innerWidth, innerHeight, Math.max(0, radius - inset), color, alpha);
	}

	public static function circle(renderer:Renderer, cx:Float, cy:Float, radius:Float, color:Int, alpha:Float):Void {
		renderer.beginPath();
		renderer.arc(cx, cy, radius, 0, FULL_TURN);
		renderer.fill(color, alpha);
	}

	public static function point(renderer:Renderer, cx:Float, cy:Float, radius:Float, color:Int, alpha:Float):Void {
		circle(renderer, cx, cy, radius, color, alpha);
	}

	/**
	 * Strokes a circle of `thickness` CSS pixels centered at (`cx`, `cy`), for point borders and
	 * hover rings.
	 */
	public static function pointOutline(renderer:Renderer, cx:Float, cy:Float, radius:Float, thickness:Float, color:Int, alpha:Float):Void {
		renderer.beginPath();
		renderer.arc(cx, cy, radius, 0, FULL_TURN);
		renderer.stroke(thickness, color, alpha);
	}

	public static function polygon(renderer:Renderer, points:Array<Point>, color:Int, alpha:Float):Void {
		renderer.beginPath();
		addPointsToPath(renderer, points);
		renderer.closePath();
		renderer.fill(color, alpha);
	}

	public static function polyline(renderer:Renderer, points:Array<Point>, thickness:Float, color:Int, alpha:Float):Void {
		renderer.beginPath();
		addPointsToPath(renderer, points);
		renderer.stroke(thickness, color, alpha);
	}

	/**
	 * Fills the ring segment centered at (`cx`, `cy`) between `startAngle` and `endAngle` in
	 * radians. The inner boundary is traced back so the sector has no hole.
	 */
	public static function annulusSector(renderer:Renderer, cx:Float, cy:Float, innerRadius:Float, outerRadius:Float, startAngle:Float, endAngle:Float, color:Int, alpha:Float):Void {
		annulusSectorPath(renderer, cx, cy, innerRadius, outerRadius, startAngle, endAngle);
		renderer.fill(color, alpha);
	}

	/**
	 * Strokes the outline of the ring segment drawn by `annulusSector`, including its two radial
	 * edges, with `thickness` CSS pixels.
	 */
	public static function annulusSectorOutline(renderer:Renderer, cx:Float, cy:Float, innerRadius:Float, outerRadius:Float, startAngle:Float, endAngle:Float, thickness:Float, color:Int, alpha:Float):Void {
		annulusSectorPath(renderer, cx, cy, innerRadius, outerRadius, startAngle, endAngle);
		renderer.stroke(thickness, color, alpha);
	}

	static function annulusSectorPath(renderer:Renderer, cx:Float, cy:Float, innerRadius:Float, outerRadius:Float, startAngle:Float, endAngle:Float):Void {
		final innerEnd = pointOnCircle(cx, cy, innerRadius, endAngle);
		final outerStart = pointOnCircle(cx, cy, outerRadius, startAngle);
		renderer.beginPath();
		renderer.moveTo(innerEnd.x, innerEnd.y);
		renderer.arc(cx, cy, innerRadius, endAngle, startAngle);
		renderer.lineTo(outerStart.x, outerStart.y);
		renderer.arc(cx, cy, outerRadius, startAngle, endAngle);
		renderer.closePath();
	}

	static function rectPath(renderer:Renderer, x:Float, y:Float, width:Float, height:Float):Void {
		renderer.beginPath();
		renderer.moveTo(x, y);
		renderer.lineTo(x + width, y);
		renderer.lineTo(x + width, y + height);
		renderer.lineTo(x, y + height);
		renderer.closePath();
	}

	static function roundedRectPath(renderer:Renderer, x:Float, y:Float, width:Float, height:Float, radius:Float):Void {
		final effectiveRadius = Math.min(radius, Math.min(width, height) / 2);
		if (effectiveRadius <= 0) {
			rectPath(renderer, x, y, width, height);
			return;
		}
		renderer.beginPath();
		renderer.moveTo(x + effectiveRadius, y);
		renderer.lineTo(x + width - effectiveRadius, y);
		renderer.arc(x + width - effectiveRadius, y + effectiveRadius, effectiveRadius, -QUARTER_TURN, 0);
		renderer.lineTo(x + width, y + height - effectiveRadius);
		renderer.arc(x + width - effectiveRadius, y + height - effectiveRadius, effectiveRadius, 0, QUARTER_TURN);
		renderer.lineTo(x + effectiveRadius, y + height);
		renderer.arc(x + effectiveRadius, y + height - effectiveRadius, effectiveRadius, QUARTER_TURN, HALF_TURN);
		renderer.lineTo(x, y + effectiveRadius);
		renderer.arc(x + effectiveRadius, y + effectiveRadius, effectiveRadius, HALF_TURN, THREE_QUARTER_TURN);
		renderer.closePath();
	}

	static function addPointsToPath(renderer:Renderer, points:Array<Point>):Void {
		if (points.length == 0) {
			return;
		}
		renderer.moveTo(points[0].x, points[0].y);
		for (index in 1...points.length) {
			renderer.lineTo(points[index].x, points[index].y);
		}
	}

	static function pointOnCircle(cx:Float, cy:Float, radius:Float, angle:Float):Point {
		return new Point(cx + radius * Math.cos(angle), cy + radius * Math.sin(angle));
	}
}
