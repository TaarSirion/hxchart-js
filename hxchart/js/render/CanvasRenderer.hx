package hxchart.js.render;

import hxchart.js.colors.Colors;
import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;
import js.Browser;
import js.html.CanvasElement;
import js.html.CanvasRenderingContext2D;
import js.html.DivElement;
import js.html.Element;
import js.html.Path2D;

private extern class TextMetricsBounds extends js.html.TextMetrics {
	var actualBoundingBoxAscent(default, null):Null<Float>;
	var actualBoundingBoxDescent(default, null):Null<Float>;
	var fontBoundingBoxAscent(default, null):Null<Float>;
	var fontBoundingBoxDescent(default, null):Null<Float>;
}

/**
 * Canvas implementation of `Renderer`: one absolutely stacked canvas per layer so a redraw clears
 * and repaints only that layer.
 */
class CanvasRenderer implements Renderer {
	static final LAYER_ORDER:Array<Layer> = [Layer.data, Layer.axisOverlay, Layer.layout, Layer.hover];
	static final DEFAULT_PIXEL_RATIO:Float = 1;
	static final FALLBACK_LINE_HEIGHT_RATIO:Float = 1.2;
	static final FULL_ALPHA:Float = 1;
	static final DEGREES_TO_RADIANS:Float = Math.PI / 180;
	static final ROUND_CAP:String = "round";
	static final ROUND_JOIN:String = "round";
	static final FONT_SIZE_UNIT:String = "px ";

	final requestedLayers:Array<Layer>;
	final surfaces:Map<Layer, CanvasSurface> = new Map();
	final measurements:Map<String, {width:Float, height:Float}> = [];

	var wrapper:Null<DivElement>;
	var active:Null<CanvasSurface>;
	var measurementContext:Null<CanvasRenderingContext2D>;
	var width:Float = 0;
	var height:Float = 0;

	/**
	 * Creates a renderer with one canvas per requested layer. Passing no list creates all four
	 * layers; the given list is filtered and stacked in canonical z-order.
	 */
	public function new(?layers:Array<Layer>) {
		requestedLayers = layers != null ? canonicalLayers(layers) : LAYER_ORDER.copy();
	}

	public function mount(container:Element):Void {
		final createdWrapper:DivElement = cast Browser.document.createElement("div");
		createdWrapper.style.position = "relative";
		createdWrapper.style.width = "100%";
		createdWrapper.style.height = "100%";
		for (layer in requestedLayers) {
			final surface = new CanvasSurface(layer);
			surfaces.set(layer, surface);
			createdWrapper.appendChild(surface.canvas);
		}
		container.appendChild(createdWrapper);
		wrapper = createdWrapper;
		measurementContext = firstSurfaceContext();
	}

	public function size(width:Float, height:Float):Void {
		requireWrapper();
		final ratio = currentPixelRatio();
		this.width = width;
		this.height = height;
		for (layer in requestedLayers) {
			final surface = surfaces.get(layer);
			if (surface != null) {
				surface.resize(width, height, ratio);
			}
		}
	}

	public function beginLayer(layer:Layer):Void {
		final surface = requireSurface(layer);
		active = surface;
		surface.clear(width, height);
	}

	public function endLayer():Void {
		active = null;
	}

	public function beginPath():Void {
		requireActiveContext().beginPath();
	}

	public function moveTo(x:Float, y:Float):Void {
		requireActiveContext().moveTo(x, y);
	}

	public function lineTo(x:Float, y:Float):Void {
		requireActiveContext().lineTo(x, y);
	}

	public function arc(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		final isCounterClockwise = end < start;
		requireActiveContext().arc(cx, cy, radius, start, end, isCounterClockwise);
	}

	public function closePath():Void {
		requireActiveContext().closePath();
	}

	public function fill(color:Int, alpha:Float):Void {
		final context = requireActiveContext();
		context.fillStyle = Colors.css(color);
		context.globalAlpha = alpha;
		context.fill();
	}

	public function stroke(width:Float, color:Int, alpha:Float):Void {
		final context = requireActiveContext();
		context.strokeStyle = Colors.css(color);
		context.globalAlpha = alpha;
		context.lineWidth = width;
		context.lineCap = ROUND_CAP;
		context.lineJoin = ROUND_JOIN;
		context.stroke();
	}

	public function text(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline):Void {
		final context = requireActiveContext();
		applyTextStyle(context, size, color, align, baseline);
		context.fillText(value, x, y);
	}

	public function textRotated(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline,
			rotation:Float):Void {
		final context = requireActiveContext();
		context.save();
		context.translate(x, y);
		context.rotate(rotation * DEGREES_TO_RADIANS);
		applyTextStyle(context, size, color, align, baseline);
		context.fillText(value, 0, 0);
		context.restore();
	}

	/**
	 * Measures `value` at `size` in CSS pixels. The height uses the font bounding box, which matches
	 * the SVG renderer's `getBBox` line height, and falls back to the glyph bounding box or
	 * `size * 1.2` when the font metrics are unavailable.
	 */
	public function measureText(value:String, size:Float):{width:Float, height:Float} {
		final key = value + "|" + Std.string(size);
		final cached = measurements.get(key);
		if (cached != null) {
			return cached;
		}
		final context = requireMeasurementContext();
		context.font = fontFor(size);
		final metrics:TextMetricsBounds = cast context.measureText(value);
		final fontAscent = metrics.fontBoundingBoxAscent;
		final fontDescent = metrics.fontBoundingBoxDescent;
		final glyphAscent = metrics.actualBoundingBoxAscent;
		final glyphDescent = metrics.actualBoundingBoxDescent;
		final measuredHeight = fontAscent != null && fontDescent != null ? fontAscent + fontDescent
			: glyphAscent != null && glyphDescent != null ? glyphAscent + glyphDescent : size * FALLBACK_LINE_HEIGHT_RATIO;
		final measured = {width: metrics.width, height: measuredHeight};
		measurements.set(key, measured);
		return measured;
	}

	/**
	 * Clips the active layer to the given rectangle in CSS pixels until `clearClipping`. Only one
	 * clip is active per layer at a time: a second call replaces the first.
	 */
	public function clipRect(x:Float, y:Float, width:Float, height:Float):Void {
		requireActiveSurface().beginClip(x, y, width, height);
	}

	public function clearClipping():Void {
		requireActiveSurface().endClip();
	}

	public function destroy():Void {
		final currentWrapper = wrapper;
		if (currentWrapper != null) {
			currentWrapper.remove();
		}
		wrapper = null;
		active = null;
		measurementContext = null;
		surfaces.clear();
		measurements.clear();
		width = 0;
		height = 0;
	}

	static function canonicalLayers(layers:Array<Layer>):Array<Layer> {
		final ordered:Array<Layer> = [];
		for (layer in LAYER_ORDER) {
			if (layers.contains(layer)) {
				ordered.push(layer);
			}
		}
		return ordered;
	}

	static function currentPixelRatio():Float {
		final ratio = Browser.window.devicePixelRatio;
		return ratio > 0 ? ratio : DEFAULT_PIXEL_RATIO;
	}

	static function fontFor(size:Float):String {
		return Std.string(size) + FONT_SIZE_UNIT + TextStyle.FAMILY;
	}

	static function applyTextStyle(context:CanvasRenderingContext2D, size:Float, color:Int, align:TextAlign,
			baseline:TextBaseline):Void {
		context.font = fontFor(size);
		context.fillStyle = Colors.css(color);
		context.globalAlpha = FULL_ALPHA;
		context.textAlign = switch (align) {
			case start: "start";
			case middle: "center";
			case end: "end";
		};
		context.textBaseline = switch (baseline) {
			case top: "hanging";
			case middle: "middle";
			case bottom: "alphabetic";
		};
	}

	function firstSurfaceContext():Null<CanvasRenderingContext2D> {
		for (layer in requestedLayers) {
			final surface = surfaces.get(layer);
			if (surface != null) {
				return surface.context;
			}
		}
		return null;
	}

	function requireWrapper():DivElement {
		final currentWrapper = wrapper;
		if (currentWrapper == null) {
			throw "CanvasRenderer: mount() must be called before drawing";
		}
		return currentWrapper;
	}

	function requireSurface(layer:Layer):CanvasSurface {
		final surface = surfaces.get(layer);
		if (surface == null) {
			throw 'CanvasRenderer: layer $layer is not mounted';
		}
		return surface;
	}

	function requireActiveSurface():CanvasSurface {
		final surface = active;
		if (surface == null) {
			throw "CanvasRenderer: no layer is active";
		}
		return surface;
	}

	function requireActiveContext():CanvasRenderingContext2D {
		return requireActiveSurface().context;
	}

	function requireMeasurementContext():CanvasRenderingContext2D {
		final current = active;
		if (current != null) {
			return current.context;
		}
		final fallback = measurementContext;
		if (fallback == null) {
			throw "CanvasRenderer: mount() must be called before measuring text";
		}
		return fallback;
	}
}

private class CanvasSurface {
	static final PIXEL_UNIT:String = "px";

	public final canvas:CanvasElement;
	public final context:CanvasRenderingContext2D;

	var isClipped:Bool = false;

	public function new(layer:Layer) {
		canvas = cast Browser.document.createElement("canvas");
		canvas.setAttribute("data-layer", Std.string(layer));
		canvas.style.position = "absolute";
		canvas.style.left = "0";
		canvas.style.top = "0";
		canvas.style.pointerEvents = "none";
		final createdContext:Null<CanvasRenderingContext2D> = canvas.getContext2d();
		if (createdContext == null) {
			throw "CanvasRenderer: 2d context is unavailable";
		}
		context = createdContext;
	}

	public function resize(width:Float, height:Float, ratio:Float):Void {
		canvas.style.width = Std.string(width) + PIXEL_UNIT;
		canvas.style.height = Std.string(height) + PIXEL_UNIT;
		canvas.width = Math.round(width * ratio);
		canvas.height = Math.round(height * ratio);
		context.setTransform(ratio, 0, 0, ratio, 0, 0);
		isClipped = false;
	}

	public function clear(width:Float, height:Float):Void {
		endClip();
		context.clearRect(0, 0, width, height);
	}

	public function beginClip(x:Float, y:Float, width:Float, height:Float):Void {
		endClip();
		final clipPath = new Path2D();
		clipPath.rect(x, y, width, height);
		context.save();
		context.clip(clipPath);
		isClipped = true;
	}

	public function endClip():Void {
		if (!isClipped) {
			return;
		}
		context.restore();
		isClipped = false;
	}
}
