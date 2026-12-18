package hxchart.js.render;

import hxchart.js.colors.Colors;
import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;
import js.Browser;
import js.html.Element;
import js.html.svg.TextElement;

/**
 * Reference `Renderer`: draws every primitive as an SVG element and keeps one element pool per
 * layer, so a redraw updates existing nodes instead of rebuilding the DOM.
 */
class SvgRenderer implements Renderer {
	static final PATH_ELEMENT:String = "path";
	static final TEXT_ELEMENT:String = "text";

	final path:PathData = new PathData();
	final measurements:Map<String, {width:Float, height:Float}> = [];

	var surface:Null<SvgSurface>;
	var activePool:Null<LayerPool>;
	var measurementSvg:Null<Element>;
	var measurementText:Null<TextElement>;
	var measuredFamily:String = TextStyle.FAMILY;

	public function new() {}

	public function mount(container:Element):Void {
		final created = new SvgSurface();
		container.appendChild(created.root);
		surface = created;
	}

	public function size(width:Float, height:Float):Void {
		final current = requireSurface();
		current.root.setAttribute("width", Std.string(width));
		current.root.setAttribute("height", Std.string(height));
		current.setClipRect(0, 0, width, height);
	}

	public function beginLayer(layer:Layer):Void {
		final pool = requireSurface().layerPool(layer);
		pool.begin();
		activePool = pool;
	}

	public function endLayer():Void {
		requireActivePool().end();
		activePool = null;
	}

	public function beginPath():Void {
		path.reset();
	}

	public function moveTo(x:Float, y:Float):Void {
		path.moveTo(x, y);
	}

	public function lineTo(x:Float, y:Float):Void {
		path.lineTo(x, y);
	}

	public function arc(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		path.arc(cx, cy, radius, start, end);
	}

	public function closePath():Void {
		path.close();
	}

	public function fill(color:Int, alpha:Float):Void {
		final element = requireActivePool().take(PATH_ELEMENT);
		element.setAttribute("d", path.data());
		element.setAttribute("fill", Colors.css(color));
		element.setAttribute("fill-opacity", Std.string(alpha));
		element.setAttribute("stroke", "none");
	}

	public function stroke(width:Float, color:Int, alpha:Float):Void {
		final element = requireActivePool().take(PATH_ELEMENT);
		element.setAttribute("d", path.data());
		element.setAttribute("fill", "none");
		element.setAttribute("stroke", Colors.css(color));
		element.setAttribute("stroke-width", Std.string(width));
		element.setAttribute("stroke-opacity", Std.string(alpha));
		element.setAttribute("stroke-linecap", "round");
		element.setAttribute("stroke-linejoin", "round");
	}

	public function text(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline):Void {
		drawText(x, y, value, size, color, align, baseline, 0);
	}

	public function textRotated(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline,
			rotation:Float):Void {
		drawText(x, y, value, size, color, align, baseline, rotation);
	}

	function drawText(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline,
			rotation:Float):Void {
		final element = requireActivePool().take(TEXT_ELEMENT);
		element.setAttribute("x", Std.string(x));
		element.setAttribute("y", Std.string(y));
		element.setAttribute("font-family", TextStyle.FAMILY);
		element.setAttribute("font-size", Std.string(size));
		element.setAttribute("fill", Colors.css(color));
		element.setAttribute("text-anchor", anchorOf(align));
		element.setAttribute("dominant-baseline", baselineOf(baseline));
		if (rotation == 0) {
			element.removeAttribute("transform");
		} else {
			element.setAttribute("transform", 'rotate($rotation $x $y)');
		}
		element.textContent = value;
	}

	public function measureText(value:String, size:Float):{width:Float, height:Float} {
		syncFamily();
		final key = value + "|" + Std.string(size);
		final cached = measurements.get(key);
		if (cached != null) {
			return cached;
		}
		final textElement = measurementTextElement();
		textElement.setAttribute("font-size", Std.string(size));
		textElement.textContent = value;
		final box = textElement.getBBox();
		final measured = {width: box.width, height: box.height};
		measurements.set(key, measured);
		return measured;
	}

	/**
	 * Restricts drawing in the active layer to the given rectangle in CSS pixels. Clipping is per
	 * layer: the clip is set on the active layer group as a whole, covers primitives already drawn
	 * there, and stays on it until `clearClipping` is called for the same layer.
	 */
	public function clipRect(x:Float, y:Float, width:Float, height:Float):Void {
		final pool = requireActivePool();
		requireSurface().setClipRect(x, y, width, height);
		pool.group.setAttribute("clip-path", 'url(#${SvgSurface.CLIP_ID})');
	}

	public function clearClipping():Void {
		requireActivePool().group.removeAttribute("clip-path");
	}

	public function destroy():Void {
		final current = surface;
		if (current != null) {
			current.root.remove();
		}
		surface = null;
		activePool = null;
		removeMeasurement();
		measurements.clear();
		path.reset();
	}

	function measurementTextElement():TextElement {
		final existing = measurementText;
		if (existing != null) {
			return existing;
		}
		final svg = SvgDom.createElement("svg");
		svg.setAttribute("aria-hidden", "true");
		svg.setAttribute("width", "1");
		svg.setAttribute("height", "1");
		svg.style.position = "absolute";
		svg.style.left = "-10000px";
		svg.style.top = "0";
		svg.style.overflow = "hidden";
		final textElement = cast(SvgDom.createElement(TEXT_ELEMENT), TextElement);
		textElement.setAttribute("font-family", TextStyle.FAMILY);
		svg.appendChild(textElement);
		measurementHost().appendChild(svg);
		measurementSvg = svg;
		measurementText = textElement;
		return textElement;
	}

	function measurementHost():Element {
		final body = Browser.document.body;
		if (body != null) {
			return body;
		}
		return Browser.document.documentElement;
	}

	function syncFamily():Void {
		if (measuredFamily == TextStyle.FAMILY) {
			return;
		}
		measuredFamily = TextStyle.FAMILY;
		measurements.clear();
		final textElement = measurementText;
		if (textElement != null) {
			textElement.setAttribute("font-family", measuredFamily);
		}
	}

	function removeMeasurement():Void {
		final svg = measurementSvg;
		if (svg != null) {
			svg.remove();
		}
		measurementSvg = null;
		measurementText = null;
	}

	function requireSurface():SvgSurface {
		final current = surface;
		if (current == null) {
			throw "SvgRenderer: mount() must be called before drawing";
		}
		return current;
	}

	function requireActivePool():LayerPool {
		final pool = activePool;
		if (pool == null) {
			throw "SvgRenderer: no layer is active";
		}
		return pool;
	}

	static function anchorOf(align:TextAlign):String {
		return switch (align) {
			case start: "start";
			case middle: "middle";
			case end: "end";
		}
	}

	static function baselineOf(baseline:TextBaseline):String {
		return switch (baseline) {
			case top: "hanging";
			case middle: "middle";
			case bottom: "alphabetic";
		}
	}
}

private class SvgSurface {
	static final LAYER_ORDER:Array<Layer> = [Layer.data, Layer.axisOverlay, Layer.layout, Layer.hover];
	public static final CLIP_ID:String = "hxchart-clip";

	public final root:Element;
	public final clipRectangle:Element;

	final pools:Map<Layer, LayerPool>;

	public function new() {
		root = SvgDom.createElement("svg");
		final defs = SvgDom.createElement("defs");
		final clipPath = SvgDom.createElement("clipPath");
		clipPath.setAttribute("id", CLIP_ID);
		clipRectangle = SvgDom.createElement("rect");
		clipPath.appendChild(clipRectangle);
		defs.appendChild(clipPath);
		root.appendChild(defs);
		pools = new Map();
		for (layer in LAYER_ORDER) {
			final group = SvgDom.createElement("g");
			group.setAttribute("data-layer", Std.string(layer));
			root.appendChild(group);
			pools.set(layer, new LayerPool(group));
		}
	}

	public function layerPool(layer:Layer):LayerPool {
		final pool = pools.get(layer);
		if (pool == null) {
			throw 'SvgRenderer: unknown layer $layer';
		}
		return pool;
	}

	public function setClipRect(x:Float, y:Float, width:Float, height:Float):Void {
		clipRectangle.setAttribute("x", Std.string(x));
		clipRectangle.setAttribute("y", Std.string(y));
		clipRectangle.setAttribute("width", Std.string(width));
		clipRectangle.setAttribute("height", Std.string(height));
	}
}

private class LayerPool {
	public final group:Element;

	final elements:Array<Element> = [];

	var used:Int = 0;

	public function new(group:Element) {
		this.group = group;
	}

	public function begin():Void {
		used = 0;
	}

	public function take(elementName:String):Element {
		if (used < elements.length) {
			final existing = elements[used];
			used++;
			if (existing.localName == elementName) {
				return existing;
			}
			final replacement = SvgDom.createElement(elementName);
			group.replaceChild(replacement, existing);
			elements[used - 1] = replacement;
			return replacement;
		}
		final created = SvgDom.createElement(elementName);
		elements.push(created);
		group.appendChild(created);
		used++;
		return created;
	}

	public function end():Void {
		while (elements.length > used) {
			final surplus = elements.pop();
			if (surplus != null) {
				surplus.remove();
			}
		}
	}
}

private class PathData {
	static final FULL_TURN:Float = 2 * Math.PI;
	static final HALF_TURN:Float = Math.PI;
	static final MINIMUM_SPAN:Float = 1e-12;

	var buffer:StringBuf = new StringBuf();
	var hasCurrentPoint:Bool = false;

	public function new() {}

	public function reset():Void {
		buffer = new StringBuf();
		hasCurrentPoint = false;
	}

	public function moveTo(x:Float, y:Float):Void {
		buffer.add('M $x $y');
		hasCurrentPoint = true;
	}

	public function lineTo(x:Float, y:Float):Void {
		if (!hasCurrentPoint) {
			moveTo(x, y);
			return;
		}
		buffer.add('L $x $y');
	}

	public function arc(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		final totalSpan = end - start;
		if (Math.abs(totalSpan) < MINIMUM_SPAN) {
			return;
		}
		ensureStartPoint(cx, cy, radius, start);
		final direction = totalSpan > 0 ? 1.0 : -1.0;
		var sweptSpan = 0.0;
		while (Math.abs(totalSpan) - Math.abs(sweptSpan) > FULL_TURN) {
			final sweepStart = start + sweptSpan;
			appendSweep(cx, cy, radius, sweepStart, sweepStart + direction * FULL_TURN);
			sweptSpan += direction * FULL_TURN;
		}
		appendSweep(cx, cy, radius, start + sweptSpan, end);
	}

	public function close():Void {
		if (!hasCurrentPoint) {
			return;
		}
		buffer.add("Z");
	}

	public function data():String {
		return buffer.toString();
	}

	function ensureStartPoint(cx:Float, cy:Float, radius:Float, start:Float):Void {
		if (hasCurrentPoint) {
			return;
		}
		moveTo(cx + radius * Math.cos(start), cy + radius * Math.sin(start));
	}

	function appendSweep(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		final span = end - start;
		if (Math.abs(span) >= FULL_TURN) {
			final middle = start + span / 2;
			appendSegment(cx, cy, radius, start, middle);
			appendSegment(cx, cy, radius, middle, end);
			return;
		}
		appendSegment(cx, cy, radius, start, end);
	}

	function appendSegment(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		final span = end - start;
		final endX = cx + radius * Math.cos(end);
		final endY = cy + radius * Math.sin(end);
		final largeArcFlag = Math.abs(span) > HALF_TURN ? 1 : 0;
		final sweepFlag = span >= 0 ? 1 : 0;
		buffer.add('A $radius $radius 0 $largeArcFlag $sweepFlag $endX $endY');
		hasCurrentPoint = true;
	}
}

private class SvgDom {
	static final NAMESPACE:String = "http://www.w3.org/2000/svg";

	public static function createElement(name:String):Element {
		return Browser.document.createElementNS(NAMESPACE, name);
	}
}
