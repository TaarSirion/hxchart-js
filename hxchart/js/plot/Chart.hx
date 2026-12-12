package hxchart.js.plot;

import hxchart.core.spec.ChartSpec;
import hxchart.core.spec.NormalizedChart;
import hxchart.core.spec.SpecTools;
import hxchart.js.colors.ColorPalettes;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;
import hxchart.js.render.RendererKind;
import hxchart.js.render.Shapes;
import hxchart.js.render.SvgRenderer;
import hxchart.js.utils.ResizeObserver;
import js.html.Element;

/**
 * Owns one chart's container, renderer and plot rect. The spec is normalized once when the chart
 * is created and the renderer kind is fixed then too. `resize()` re-reads the container size and
 * repaints; a `ResizeObserver` calls it whenever the container changes size. `destroy()` is
 * idempotent and releases the renderer and the container reference.
 */
class Chart<Tx, Ty> {
	// TODO(06): replaced by measured axis gutters
	static final PROVISIONAL_MARGIN_LEFT:Float = 60;
	static final PROVISIONAL_MARGIN_RIGHT:Float = 20;
	static final PROVISIONAL_MARGIN_TOP:Float = 30;
	static final PROVISIONAL_MARGIN_BOTTOM:Float = 40;

	static final CHART_BACKGROUND_COLOR:Int = 0xFFFFFF;
	static final PLOT_BACKGROUND_COLOR:Int = 0xFFFFFF;
	static final PLOT_BORDER_COLOR:Int = 0x333333;
	static final PLOT_BORDER_WIDTH:Float = 1;
	static final FULL_ALPHA:Float = 1;

	public var spec:Null<ChartSpec<Tx, Ty>>;
	public var plotRect:PlotRect;
	public var container:Element;

	var renderer:Null<Renderer>;
	var normalized:Null<NormalizedChart<Tx, Ty>>;
	var resizeObserver:Null<ResizeObserver>;

	@:keep
	public function new(spec:ChartSpec<Tx, Ty>, container:Element, ?renderer:RendererKind) {
		this.spec = spec;
		this.container = container;
		this.plotRect = {x: 0, y: 0, width: 0, height: 0};
		this.normalized = normalizeSpec(spec);
		container.innerHTML = "";
		final createdRenderer = createRenderer(renderer);
		this.renderer = createdRenderer;
		createdRenderer.mount(container);
		final observer = new ResizeObserver(() -> resize());
		this.resizeObserver = observer;
		observer.observe(container);
		resize();
	}

	@:keep
	public function getSpec():ChartSpec<Tx, Ty> {
		final currentSpec = spec;
		if (currentSpec == null) {
			throw "Chart: no spec is available";
		}
		return currentSpec;
	}

	@:keep
	public function resize():Void {
		final currentRenderer = renderer;
		final currentContainer = container;
		if (currentRenderer == null || currentContainer == null) {
			return;
		}
		final width = currentContainer.clientWidth;
		final height = currentContainer.clientHeight;
		if (width == 0 || height == 0) {
			return;
		}
		currentRenderer.size(width, height);
		plotRect = plotRectFor(width, height);
		repaint(currentRenderer, width, height);
	}

	@:keep
	public function destroy():Void {
		final observer = resizeObserver;
		if (observer != null) {
			observer.disconnect();
			resizeObserver = null;
		}
		final currentRenderer = renderer;
		if (currentRenderer != null) {
			currentRenderer.destroy();
			renderer = null;
		}
		container = null;
	}

	function normalizeSpec(spec:ChartSpec<Tx, Ty>):Null<NormalizedChart<Tx, Ty>> {
		if (spec.trails == null || spec.trails.length == 0) {
			return null;
		}
		return SpecTools.normalize(spec, ColorPalettes.defaultColors);
	}

	static function createRenderer(kind:Null<RendererKind>):Renderer {
		final resolvedKind = kind != null ? kind : RendererKind.defaultKind();
		return switch (resolvedKind) {
			case svg: new SvgRenderer();
			case canvas | webgl: throw 'renderer not implemented yet: $resolvedKind';
		}
	}

	static function plotRectFor(width:Float, height:Float):PlotRect {
		return {
			x: PROVISIONAL_MARGIN_LEFT,
			y: PROVISIONAL_MARGIN_TOP,
			width: Math.max(0, width - PROVISIONAL_MARGIN_LEFT - PROVISIONAL_MARGIN_RIGHT),
			height: Math.max(0, height - PROVISIONAL_MARGIN_TOP - PROVISIONAL_MARGIN_BOTTOM)
		};
	}

	function repaint(renderer:Renderer, width:Float, height:Float):Void {
		renderer.beginLayer(Layer.data);
		drawFrame(renderer, plotRect, width, height);
		renderer.endLayer();
		clearLayer(renderer, Layer.axisOverlay);
		clearLayer(renderer, Layer.layout);
		clearLayer(renderer, Layer.hover);
	}

	static function drawFrame(renderer:Renderer, plotRect:PlotRect, width:Float, height:Float):Void {
		Shapes.rect(renderer, 0, 0, width, height, CHART_BACKGROUND_COLOR, FULL_ALPHA);
		Shapes.rect(renderer, plotRect.x, plotRect.y, plotRect.width, plotRect.height, PLOT_BACKGROUND_COLOR, FULL_ALPHA);
		drawPlotBorder(renderer, plotRect);
	}

	static function drawPlotBorder(renderer:Renderer, plotRect:PlotRect):Void {
		renderer.beginPath();
		renderer.moveTo(plotRect.x, plotRect.y);
		renderer.lineTo(plotRect.x + plotRect.width, plotRect.y);
		renderer.lineTo(plotRect.x + plotRect.width, plotRect.y + plotRect.height);
		renderer.lineTo(plotRect.x, plotRect.y + plotRect.height);
		renderer.closePath();
		renderer.stroke(PLOT_BORDER_WIDTH, PLOT_BORDER_COLOR, FULL_ALPHA);
	}

	static function clearLayer(renderer:Renderer, layer:Layer):Void {
		renderer.beginLayer(layer);
		renderer.endLayer();
	}
}
