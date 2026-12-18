package hxchart.js.render;

import hxchart.core.utils.Point;
import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;
import js.Browser;
import js.html.CanvasElement;
import js.html.DivElement;
import js.html.Element;
import js.html.webgl.ContextAttributes;
import js.html.webgl.Extension;
import js.html.webgl.GL;
import js.html.webgl.Program;
import js.html.webgl.RenderingContext;
import js.html.webgl.Shader;
import js.html.webgl.UniformLocation;
import js.html.webgl.extension.WEBGLLoseContext;
import js.lib.Float32Array;

/**
 * WebGL implementation of `Renderer`. The data layer is drawn on a GL canvas; the three overlay
 * layers are delegated to an internal `CanvasRenderer`, so callers never choose a surface.
 */
class WebglRenderer implements Renderer {
	static final DEFAULT_PIXEL_RATIO:Float = 1;

	final overlay:CanvasRenderer;
	final path:GlPath = new GlPath();

	var wrapper:Null<DivElement>;
	var surface:Null<GlSurface>;
	var activeLayer:Null<Layer>;

	public function new() {
		overlay = new CanvasRenderer([Layer.axisOverlay, Layer.layout, Layer.hover]);
	}

	public function mount(container:Element):Void {
		final createdWrapper:DivElement = cast Browser.document.createElement("div");
		createdWrapper.style.position = "relative";
		createdWrapper.style.width = "100%";
		createdWrapper.style.height = "100%";
		final createdSurface = new GlSurface();
		createdWrapper.appendChild(createdSurface.canvas);
		overlay.mount(createdWrapper);
		container.appendChild(createdWrapper);
		wrapper = createdWrapper;
		surface = createdSurface;
	}

	public function size(width:Float, height:Float):Void {
		requireSurface().resize(width, height, currentPixelRatio());
		overlay.size(width, height);
	}

	public function beginLayer(layer:Layer):Void {
		if (layer == Layer.data) {
			requireSurface().clear();
			activeLayer = layer;
			return;
		}
		overlay.beginLayer(layer);
		activeLayer = layer;
	}

	public function endLayer():Void {
		final layer = activeLayer;
		if (layer != null && layer != Layer.data) {
			overlay.endLayer();
		}
		activeLayer = null;
	}

	public function beginPath():Void {
		if (activeLayer == Layer.data) {
			path.reset();
			return;
		}
		overlay.beginPath();
	}

	public function moveTo(x:Float, y:Float):Void {
		if (activeLayer == Layer.data) {
			path.moveTo(x, y);
			return;
		}
		overlay.moveTo(x, y);
	}

	public function lineTo(x:Float, y:Float):Void {
		if (activeLayer == Layer.data) {
			path.lineTo(x, y);
			return;
		}
		overlay.lineTo(x, y);
	}

	public function arc(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		if (activeLayer == Layer.data) {
			path.arc(cx, cy, radius, start, end);
			return;
		}
		overlay.arc(cx, cy, radius, start, end);
	}

	public function closePath():Void {
		if (activeLayer == Layer.data) {
			path.closePath();
			return;
		}
		overlay.closePath();
	}

	public function fill(color:Int, alpha:Float):Void {
		if (activeLayer == Layer.data) {
			requireSurface().draw(path.fillVertices(), color, alpha);
			return;
		}
		overlay.fill(color, alpha);
	}

	public function stroke(width:Float, color:Int, alpha:Float):Void {
		if (activeLayer == Layer.data) {
			requireSurface().draw(path.strokeVertices(width), color, alpha);
			return;
		}
		overlay.stroke(width, color, alpha);
	}

	public function text(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline):Void {
		overlay.text(x, y, value, size, color, align, baseline);
	}

	public function textRotated(x:Float, y:Float, value:String, size:Float, color:Int, align:TextAlign, baseline:TextBaseline,
			rotation:Float):Void {
		overlay.textRotated(x, y, value, size, color, align, baseline, rotation);
	}

	public function measureText(value:String, size:Float):{width:Float, height:Float} {
		return overlay.measureText(value, size);
	}

	public function clipRect(x:Float, y:Float, width:Float, height:Float):Void {
		if (activeLayer == Layer.data) {
			requireSurface().clipRect(x, y, width, height);
			return;
		}
		overlay.clipRect(x, y, width, height);
	}

	public function clearClipping():Void {
		if (activeLayer == Layer.data) {
			requireSurface().clearClipping();
			return;
		}
		overlay.clearClipping();
	}

	public function destroy():Void {
		final currentWrapper = wrapper;
		if (currentWrapper != null) {
			currentWrapper.remove();
		}
		final currentSurface = surface;
		if (currentSurface != null) {
			currentSurface.destroy();
		}
		overlay.destroy();
		wrapper = null;
		surface = null;
		activeLayer = null;
		path.reset();
	}

	static function currentPixelRatio():Float {
		final ratio = Browser.window.devicePixelRatio;
		return ratio > 0 ? ratio : DEFAULT_PIXEL_RATIO;
	}

	function requireSurface():GlSurface {
		final current = surface;
		if (current == null) {
			throw "WebglRenderer: mount() must be called before drawing";
		}
		return current;
	}
}

private class GlSurface {
	static final PIXEL_UNIT:String = "px";
	static final COORDINATES_PER_VERTEX:Int = 2;
	static final MAX_CHANNEL:Int = 0xFF;
	static final MAX_CHANNEL_VALUE:Float = 255;
	static final RED_SHIFT:Int = 16;
	static final GREEN_SHIFT:Int = 8;
	static final VERTEX_SHADER_SOURCE:String = "attribute vec2 position;\nuniform vec2 resolution;\nvoid main() {\n"
		+ "vec2 clip = position / resolution * 2.0 - 1.0;\n"
		+ "gl_Position = vec4(clip.x, -clip.y, 0.0, 1.0);\n"
		+ "}";
	static final FRAGMENT_SHADER_SOURCE:String = "precision mediump float;\nuniform vec4 color;\nvoid main() {\n"
		+ "gl_FragColor = color;\n"
		+ "}";
	static final ATTRIBUTE_POSITION:String = "position";
	static final UNIFORM_RESOLUTION:String = "resolution";
	static final UNIFORM_COLOR:String = "color";

	public final canvas:CanvasElement;
	public final context:RenderingContext;

	final program:Program;
	final vertexBuffer:js.html.webgl.Buffer;
	final positionLocation:Int;
	final resolutionLocation:UniformLocation;
	final colorLocation:UniformLocation;

	var cssWidth:Float = 1;
	var cssHeight:Float = 1;
	var pixelRatio:Float = 1;

	public function new() {
		final createdCanvas:CanvasElement = cast Browser.document.createElement("canvas");
		createdCanvas.setAttribute("data-layer", Std.string(Layer.data));
		createdCanvas.style.position = "absolute";
		createdCanvas.style.left = "0";
		createdCanvas.style.top = "0";
		createdCanvas.style.pointerEvents = "none";
		canvas = createdCanvas;
		context = createContext(createdCanvas);
		program = createProgram(context);
		vertexBuffer = requireBuffer(context);
		positionLocation = requireAttribute(context, program, ATTRIBUTE_POSITION);
		resolutionLocation = requireUniform(context, program, UNIFORM_RESOLUTION);
		colorLocation = requireUniform(context, program, UNIFORM_COLOR);
		configure();
	}

	public function resize(width:Float, height:Float, ratio:Float):Void {
		canvas.style.width = Std.string(width) + PIXEL_UNIT;
		canvas.style.height = Std.string(height) + PIXEL_UNIT;
		canvas.width = Math.round(width * ratio);
		canvas.height = Math.round(height * ratio);
		cssWidth = width;
		cssHeight = height;
		pixelRatio = ratio;
		context.viewport(0, 0, canvas.width, canvas.height);
		context.disable(GL.SCISSOR_TEST);
	}

	public function clear():Void {
		context.disable(GL.SCISSOR_TEST);
		context.clear(GL.COLOR_BUFFER_BIT);
	}

	public function draw(vertices:Array<Float>, color:Int, alpha:Float):Void {
		if (vertices.length == 0) {
			return;
		}
		context.bufferData(GL.ARRAY_BUFFER, Float32Array.from(vertices), GL.DYNAMIC_DRAW);
		context.uniform2f(resolutionLocation, cssWidth, cssHeight);
		context.uniform4f(colorLocation, channelOf(color, RED_SHIFT), channelOf(color, GREEN_SHIFT), channelOf(color, 0), alpha);
		context.drawArrays(GL.TRIANGLES, 0, Std.int(vertices.length / COORDINATES_PER_VERTEX));
	}

	public function clipRect(x:Float, y:Float, width:Float, height:Float):Void {
		final left:Int = Std.int(Math.round(x * pixelRatio));
		final top:Int = Std.int(Math.round(y * pixelRatio));
		final right:Int = Std.int(Math.round((x + width) * pixelRatio));
		final bottom:Int = Std.int(Math.round((y + height) * pixelRatio));
		context.enable(GL.SCISSOR_TEST);
		context.scissor(left, canvas.height - bottom, Std.int(Math.max(0, right - left)), Std.int(Math.max(0, bottom - top)));
	}

	public function clearClipping():Void {
		context.disable(GL.SCISSOR_TEST);
	}

	public function destroy():Void {
		context.deleteBuffer(vertexBuffer);
		context.deleteProgram(program);
		final extension:Null<WEBGLLoseContext> = context.getExtension(Extension.WEBGL_lose_context);
		if (extension != null) {
			extension.loseContext();
		}
		canvas.remove();
	}

	function configure():Void {
		context.enable(GL.BLEND);
		context.blendFuncSeparate(GL.SRC_ALPHA, GL.ONE_MINUS_SRC_ALPHA, GL.ONE, GL.ONE_MINUS_SRC_ALPHA);
		context.disable(GL.DEPTH_TEST);
		context.disable(GL.STENCIL_TEST);
		context.disable(GL.SCISSOR_TEST);
		context.clearColor(0, 0, 0, 0);
		context.useProgram(program);
		context.bindBuffer(GL.ARRAY_BUFFER, vertexBuffer);
		context.enableVertexAttribArray(positionLocation);
		context.vertexAttribPointer(positionLocation, COORDINATES_PER_VERTEX, GL.FLOAT, false, 0, 0);
	}

	static function createContext(canvas:CanvasElement):RenderingContext {
		final attributes:ContextAttributes = {antialias: true, alpha: true, preserveDrawingBuffer: false};
		final webgl2:Null<RenderingContext> = cast canvas.getContext("webgl2", attributes);
		if (webgl2 != null) {
			return webgl2;
		}
		final webgl:Null<RenderingContext> = cast canvas.getContext("webgl", attributes);
		if (webgl != null) {
			return webgl;
		}
		throw "renderer unavailable: webgl";
	}

	static function createProgram(context:RenderingContext):Program {
		final vertexShader = compileShader(context, GL.VERTEX_SHADER, VERTEX_SHADER_SOURCE);
		final fragmentShader = compileShader(context, GL.FRAGMENT_SHADER, FRAGMENT_SHADER_SOURCE);
		final program:Null<Program> = context.createProgram();
		if (program == null) {
			context.deleteShader(vertexShader);
			context.deleteShader(fragmentShader);
			throw "WebglRenderer: program allocation failed";
		}
		context.attachShader(program, vertexShader);
		context.attachShader(program, fragmentShader);
		context.linkProgram(program);
		final linked:Bool = context.getProgramParameter(program, GL.LINK_STATUS) == true;
		context.deleteShader(vertexShader);
		context.deleteShader(fragmentShader);
		if (!linked) {
			final log = context.getProgramInfoLog(program);
			context.deleteProgram(program);
			throw 'WebglRenderer: program link failed: $log';
		}
		return program;
	}

	static function compileShader(context:RenderingContext, type:Int, source:String):Shader {
		final shader:Null<Shader> = context.createShader(type);
		if (shader == null) {
			throw "WebglRenderer: shader allocation failed";
		}
		context.shaderSource(shader, source);
		context.compileShader(shader);
		final compiled:Bool = context.getShaderParameter(shader, GL.COMPILE_STATUS) == true;
		if (!compiled) {
			final log = context.getShaderInfoLog(shader);
			context.deleteShader(shader);
			throw 'WebglRenderer: shader compile failed: $log';
		}
		return shader;
	}

	static function requireBuffer(context:RenderingContext):js.html.webgl.Buffer {
		final buffer:Null<js.html.webgl.Buffer> = context.createBuffer();
		if (buffer == null) {
			throw "WebglRenderer: buffer allocation failed";
		}
		return buffer;
	}

	static function requireAttribute(context:RenderingContext, program:Program, name:String):Int {
		final location = context.getAttribLocation(program, name);
		if (location < 0) {
			throw 'WebglRenderer: missing attribute $name';
		}
		return location;
	}

	static function requireUniform(context:RenderingContext, program:Program, name:String):UniformLocation {
		final location:Null<UniformLocation> = context.getUniformLocation(program, name);
		if (location == null) {
			throw 'WebglRenderer: missing uniform $name';
		}
		return location;
	}

	static function channelOf(color:Int, shift:Int):Float {
		return ((color >> shift) & MAX_CHANNEL) / MAX_CHANNEL_VALUE;
	}
}

private class GlPath {
	static final ARC_SEGMENT_ANGLE:Float = Math.PI / 16;
	static final MIN_ARC_SEGMENTS:Float = 8;
	static final POINT_EPSILON:Float = 1e-9;

	final subpaths:Array<Subpath> = [];

	var current:Null<Subpath>;

	public function new() {}

	public function reset():Void {
		subpaths.resize(0);
		current = null;
	}

	public function moveTo(x:Float, y:Float):Void {
		startSubpathAt(x, y);
	}

	public function lineTo(x:Float, y:Float):Void {
		final existing = current;
		if (existing == null) {
			startSubpathAt(x, y);
			return;
		}
		if (existing.closed) {
			final start = existing.points[0];
			final reopened = startSubpathAt(start.x, start.y);
			appendPoint(reopened, x, y);
			return;
		}
		appendPoint(existing, x, y);
	}

	public function arc(cx:Float, cy:Float, radius:Float, start:Float, end:Float):Void {
		final span = end - start;
		if (Math.abs(span) < POINT_EPSILON) {
			return;
		}
		final startX = cx + radius * Math.cos(start);
		final startY = cy + radius * Math.sin(start);
		final existing = current;
		var target:Subpath;
		if (existing == null) {
			target = startSubpathAt(startX, startY);
		} else if (existing.closed) {
			target = startSubpathAt(startX, startY);
		} else {
			target = existing;
			appendPoint(target, startX, startY);
		}
		final segmentCount = Std.int(Math.max(MIN_ARC_SEGMENTS, Math.ceil(Math.abs(span) / ARC_SEGMENT_ANGLE)));
		for (index in 1...(segmentCount + 1)) {
			final angle = start + span * index / segmentCount;
			appendPoint(target, cx + radius * Math.cos(angle), cy + radius * Math.sin(angle));
		}
	}

	public function closePath():Void {
		final existing = current;
		if (existing == null) {
			return;
		}
		existing.closed = true;
	}

	public function fillVertices():Array<Float> {
		final vertices:Array<Float> = [];
		for (subpath in subpaths) {
			for (point in Triangulate.triangulate(subpath.points)) {
				vertices.push(point.x);
				vertices.push(point.y);
			}
		}
		return vertices;
	}

	public function strokeVertices(width:Float):Array<Float> {
		return StrokeGeometry.build(subpaths, width);
	}

	function startSubpathAt(x:Float, y:Float):Subpath {
		final points = [new Point(x, y)];
		final created = new Subpath(points);
		subpaths.push(created);
		current = created;
		return created;
	}

	function appendPoint(target:Subpath, x:Float, y:Float):Void {
		final points = target.points;
		if (points.length > 0) {
			final last = points[points.length - 1];
			if (Math.abs(last.x - x) <= POINT_EPSILON && Math.abs(last.y - y) <= POINT_EPSILON) {
				return;
			}
		}
		points.push(new Point(x, y));
	}
}

private class Subpath {
	public final points:Array<Point>;
	public var closed:Bool = false;

	public function new(points:Array<Point>) {
		this.points = points;
	}
}

private class StrokeGeometry {
	static final POINT_EPSILON:Float = 1e-9;
	static final MINIMUM_ANGLE:Float = 1e-9;
	static final ROUND_SEGMENT_ANGLE:Float = Math.PI / 16;
	static final HALF_TURN:Float = Math.PI;

	public static function build(subpaths:Array<Subpath>, width:Float):Array<Float> {
		final vertices:Array<Float> = [];
		if (width <= 0) {
			return vertices;
		}
		final radius = width / 2;
		for (subpath in subpaths) {
			addSubpath(subpath, radius, vertices);
		}
		return vertices;
	}

	static function addSubpath(subpath:Subpath, radius:Float, vertices:Array<Float>):Void {
		final points = cleanedPoints(subpath);
		if (points.length < 2) {
			return;
		}
		final isClosed = subpath.closed;
		final segmentCount = isClosed ? points.length : points.length - 1;
		final directions:Array<Point> = [];
		for (index in 0...segmentCount) {
			final from = points[index];
			final to = points[(index + 1) % points.length];
			final direction = directionOf(from, to);
			directions.push(direction);
			addSegment(from, to, direction, radius, vertices);
		}
		if (isClosed) {
			addClosedJoins(points, directions, radius, vertices);
			return;
		}
		addOpenJoins(points, directions, radius, vertices);
		addOpenCaps(points, directions, radius, vertices);
	}

	static function cleanedPoints(subpath:Subpath):Array<Point> {
		final cleaned:Array<Point> = [];
		for (point in subpath.points) {
			if (cleaned.length == 0 || !samePoint(cleaned[cleaned.length - 1], point)) {
				cleaned.push(point);
			}
		}
		if (subpath.closed && cleaned.length > 1 && samePoint(cleaned[0], cleaned[cleaned.length - 1])) {
			cleaned.pop();
		}
		return cleaned;
	}

	static function samePoint(first:Point, second:Point):Bool {
		return Math.abs(first.x - second.x) <= POINT_EPSILON && Math.abs(first.y - second.y) <= POINT_EPSILON;
	}

	static function directionOf(from:Point, to:Point):Point {
		final deltaX = to.x - from.x;
		final deltaY = to.y - from.y;
		final length = Math.sqrt(deltaX * deltaX + deltaY * deltaY);
		return new Point(deltaX / length, deltaY / length);
	}

	static function addSegment(from:Point, to:Point, direction:Point, radius:Float, vertices:Array<Float>):Void {
		final offsetX = -direction.y * radius;
		final offsetY = direction.x * radius;
		final fromNormal = new Point(from.x + offsetX, from.y + offsetY);
		final fromOpposite = new Point(from.x - offsetX, from.y - offsetY);
		final toNormal = new Point(to.x + offsetX, to.y + offsetY);
		final toOpposite = new Point(to.x - offsetX, to.y - offsetY);
		addTriangle(vertices, fromNormal, fromOpposite, toNormal);
		addTriangle(vertices, toNormal, fromOpposite, toOpposite);
	}

	static function addClosedJoins(points:Array<Point>, directions:Array<Point>, radius:Float, vertices:Array<Float>):Void {
		for (index in 0...points.length) {
			final incoming = directions[(index + directions.length - 1) % directions.length];
			addJoin(points[index], incoming, directions[index], radius, vertices);
		}
	}

	static function addOpenJoins(points:Array<Point>, directions:Array<Point>, radius:Float, vertices:Array<Float>):Void {
		final lastInterior = points.length - 1;
		for (index in 1...lastInterior) {
			addJoin(points[index], directions[index - 1], directions[index], radius, vertices);
		}
	}

	static function addOpenCaps(points:Array<Point>, directions:Array<Point>, radius:Float, vertices:Array<Float>):Void {
		final firstDirection = directions[0];
		final startNormal = new Point(-firstDirection.y, firstDirection.x);
		addSector(points[0], radius, Math.atan2(startNormal.y, startNormal.x), HALF_TURN, vertices);
		final lastDirection = directions[directions.length - 1];
		final endNormal = new Point(lastDirection.y, -lastDirection.x);
		addSector(points[points.length - 1], radius, Math.atan2(endNormal.y, endNormal.x), HALF_TURN, vertices);
	}

	static function addJoin(center:Point, incoming:Point, outgoing:Point, radius:Float, vertices:Array<Float>):Void {
		final delta = Math.atan2(incoming.x * outgoing.y - incoming.y * outgoing.x,
			incoming.x * outgoing.x + incoming.y * outgoing.y);
		if (Math.abs(delta) <= MINIMUM_ANGLE) {
			return;
		}
		final normalX = -incoming.y;
		final normalY = incoming.x;
		final startX = delta > 0 ? -normalX : normalX;
		final startY = delta > 0 ? -normalY : normalY;
		addSector(center, radius, Math.atan2(startY, startX), delta, vertices);
	}

	static function addSector(center:Point, radius:Float, startAngle:Float, sweep:Float, vertices:Array<Float>):Void {
		final steps = Std.int(Math.max(1, Math.ceil(Math.abs(sweep) / ROUND_SEGMENT_ANGLE)));
		var previous = new Point(center.x + radius * Math.cos(startAngle), center.y + radius * Math.sin(startAngle));
		for (step in 1...(steps + 1)) {
			final angle = startAngle + sweep * step / steps;
			final currentPoint = new Point(center.x + radius * Math.cos(angle), center.y + radius * Math.sin(angle));
			addTriangle(vertices, center, previous, currentPoint);
			previous = currentPoint;
		}
	}

	static function addTriangle(vertices:Array<Float>, first:Point, second:Point, third:Point):Void {
		vertices.push(first.x);
		vertices.push(first.y);
		vertices.push(second.x);
		vertices.push(second.y);
		vertices.push(third.x);
		vertices.push(third.y);
	}
}
