package hxchart.js.render;

import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;
import js.html.Element;

/**
 * Technique-neutral drawing surface shared by the SVG, Canvas and WebGL renderers.
 * Coordinates are CSS pixels, colors are `0xRRGGBB` and alpha is in `0..1`.
 */
interface Renderer {
	/**
	 * Attaches the renderer's surface to `container`. Called once, before `size`.
	 */
	public function mount(container:Element):Void;

	/**
	 * Resizes the drawing surface to `width` by `height` CSS pixels.
	 */
	public function size(width:Float, height:Float):Void;

	/**
	 * Starts drawing into `layer`. Layers stack in `Layer` order and only one is active at a time.
	 */
	public function beginLayer(layer:Layer):Void;

	/**
	 * Ends the active layer and flushes its primitives.
	 */
	public function endLayer():Void;

	/**
	 * Discards the current path and starts a new one. The path then persists across any number of
	 * `fill` and `stroke` calls until the next `beginPath`.
	 */
	public function beginPath():Void;

	/**
	 * Starts a new subpath at (`x`, `y`).
	 */
	public function moveTo(x:Float, y:Float):Void;

	/**
	 * Appends a straight segment from the current point to (`x`, `y`).
	 */
	public function lineTo(x:Float, y:Float):Void;

	/**
	 * Appends a circular arc centered at (`cx`, `cy`), sweeping from `start` to `end` in radians.
	 * A positive span runs clockwise and a negative span counter-clockwise. When a subpath is
	 * open, the arc start is joined to the current point by a line, as Canvas does.
	 */
	public function arc(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void;

	/**
	 * Closes the current subpath back to its first point.
	 */
	public function closePath():Void;

	/**
	 * Fills the current path with `color` and `alpha`, emitting exactly one primitive. The path is
	 * kept for a following `stroke`.
	 */
	public function fill(color:Int, alpha:Float):Void;

	/**
	 * Strokes the current path with `width` CSS pixels, `color` and `alpha`, emitting exactly one
	 * primitive. Strokes are round-capped and round-joined.
	 */
	public function stroke(width:Float, color:Int, alpha:Float):Void;

	/**
	 * Draws one line of `value` with its anchor at (`x`, `y`): `align` places the text horizontally
	 * and `baseline` vertically around the anchor. `size` is in CSS pixels and the family is
	 * `TextStyle.FAMILY`.
	 */
	public function text(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline):Void;

	/**
	 * Draws one line of `value` like `text`, then rotates the glyph run clockwise by
	 * `rotation` degrees around its anchor (`x`, `y`). `rotation` 0 is identical to `text`.
	 */
	public function textRotated(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline,
		rotation:Float):Void;

	/**
	 * Measures `value` at `size` in CSS pixels without drawing it, for the `TextStyle.FAMILY` font.
	 */
	public function measureText(value:String, size:Float):{width:Float, height:Float};

	/**
	 * Restricts drawing to the given rectangle for the active layer until `clearClipping` is called.
	 */
	public function clipRect(x:Float, y:Float, width:Float, height:Float):Void;

	/**
	 * Removes the clip set by `clipRect` from the active layer.
	 */
	public function clearClipping():Void;

	/**
	 * Releases the drawing surface and any cached resources.
	 */
	public function destroy():Void;
}
