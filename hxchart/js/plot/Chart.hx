package hxchart.js.plot;

import hxchart.core.axis.AxisInfo;
import hxchart.core.chart.Invalidation;
import hxchart.core.chart.InvalidationFlag;
import hxchart.core.coordinates.CoordinateSystem;
import hxchart.core.events.EventBus;
import hxchart.core.legend.LegendPosition;
import hxchart.core.spec.ChartSpec;
import hxchart.core.spec.InteractionSpec;
import hxchart.core.spec.LayoutSpec;
import hxchart.core.spec.NormalizedChart;
import hxchart.core.spec.SpecDiff;
import hxchart.core.spec.SpecTools;
import hxchart.core.styling.ChartTheme;
import hxchart.core.tickinfo.DateTickInfo;
import hxchart.core.tickinfo.DomainEvent;
import hxchart.core.tickinfo.NumericTickInfo;
import hxchart.core.tickinfo.TickInfo;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;
import hxchart.js.axis.Axis;
import hxchart.js.axis.Axis.AxisLayout;
import hxchart.js.axis.AxisInfoTools;
import hxchart.js.axis.AxisTools;
import hxchart.js.colors.ColorPalettes;
import hxchart.js.interaction.InteractionManager;
import hxchart.js.legend.Legend;
import hxchart.js.render.CanvasRenderer;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;
import hxchart.js.render.RendererKind;
import hxchart.js.render.Shapes;
import hxchart.js.render.SvgRenderer;
import hxchart.js.render.TextStyle;
import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;
import hxchart.js.render.WebglRenderer;
import hxchart.js.trails.Bar;
import hxchart.js.trails.Geo;
import hxchart.js.trails.Pie;
import hxchart.js.trails.Scatter;
import hxchart.js.trails.TrailRenderer;
import hxchart.js.trails.VoteBar;
import hxchart.js.utils.ResizeObserver;
import js.html.Element;

private typedef PlotSpan = {
	xInfo:AxisInfo,
	yInfo:AxisInfo,
	xStart:Point,
	yStart:Point,
	xLength:Float,
	yLength:Float
};

private typedef LayoutFrame = {
	area:PlotRect,
	legendPanel:Null<PlotRect>
};

private typedef AxisPlan = {
	newInfos:Map<String, AxisInfo>,
	canonical:Map<String, AxisInfo>,
	changedPairs:Map<String, Bool>,
	hasAnyChanges:Bool
};

/**
 * Owns one chart's container, renderer, axis overlay and plot rect. The spec is normalized
 * when the chart is created, and `update()` re-normalizes and diffs it; the renderer kind stays
 * fixed for the chart's lifetime. `resize()` re-reads the container size and repaints; a
 * `ResizeObserver` calls it whenever the container changes size. `destroy()` is idempotent and
 * releases the renderer and the container reference.
 *
 * `axes` is keyed by axis id; every axis carries the pair key it belongs to. The plot rect is
 * derived from the pair's measured tick margins, and `coreCoordinateSystem` is that same span
 * in axis layout units (the space `ConvertCoords` maps from). Tick margins only ever grow, so a
 * chart that gains a wider label keeps its layout instead of oscillating between frames. With
 * more than one axis pair, the first pair defines the chart-wide plot rect.
 */
class Chart<Tx, Ty> {
	static final CHART_BACKGROUND_COLOR:Int = 0xFFFFFF;
	static final PLOT_BACKGROUND_COLOR:Int = 0xFFFFFF;
	static final PLOT_BORDER_COLOR:Int = 0x333333;
	static final PLOT_BORDER_WIDTH:Float = 1;
	static final FULL_ALPHA:Float = 1;
	static final MARGIN_TOLERANCE:Float = 0.25;
	static final MINIMUM_AXIS_CHART_SIZE:Float = 40;
	static final MAX_PERCENT:Float = 100;
	static final MINIMUM_EXTENT:Float = 0;
	static final LEGEND_MARGIN:Float = 10;
	static final TITLE_TOP_MARGIN:Float = 8;
	static final TITLE_BOTTOM_GAP:Float = 8;
	static final TITLE_GAP:Float = 2;
	static final ORIGINAL_DOMAIN_EPSILON:Float = 1e-9;

	public var spec:Null<ChartSpec<Tx, Ty>>;
	public var plotRect:PlotRect;
	public var container:Element;
	public var axes:Map<String, Axis> = new Map();
	public var coreCoordinateSystem:CoordinateSystem;
	public var legend:Null<Legend>;

	/** Typed chart events (hover, leave, click, zoom, legend toggle); one bus per chart. */
	public var eventBus:EventBus<Tx, Ty> = new EventBus<Tx, Ty>();

	/** One renderer per normalized trail, in trail order. */
	public var trails:Array<TrailRenderer<Dynamic, Dynamic>> = [];

	/** Pending invalidation flags per trail, aligned with `trails`; consumed by the next draw. */
	public var trailInvalidations:Array<Null<Invalidation>> = [];

	/** Group names toggled off through the legend; every draw reads it so a redraw dims the node. */
	public var hiddenGroups:Map<String, Bool> = new Map();

	/** Axis id to the zoom/pan domain; axes absent here keep their original domain. */
	public var zoomDomains:Map<String, {min:Float, max:Float}> = new Map();

	var renderer:Null<Renderer>;
	var normalized:Null<NormalizedChart<Tx, Ty>>;
	var resizeObserver:Null<ResizeObserver>;
	var interaction:Null<InteractionManager>;
	var axisLayouts:Map<String, AxisLayout> = new Map();
	var axisOrder:Array<Axis> = [];
	var primaryLayout:Null<AxisLayout>;
	var originalTickInfos:Map<String, TickInfo> = new Map();
	var originalTickMargins:Map<String, Float> = new Map();
	var lastWidth:Float = 0;
	var lastHeight:Float = 0;

	@:keep
	public function new(spec:ChartSpec<Tx, Ty>, container:Element, ?renderer:RendererKind) {
		this.spec = spec;
		this.container = container;
		this.plotRect = {x: 0, y: 0, width: 0, height: 0};
		this.coreCoordinateSystem = new CoordinateSystem();
		this.normalized = normalizeSpec(spec);
		this.rebuildLegend();
		container.innerHTML = "";
		final createdRenderer = createRenderer(renderer);
		this.renderer = createdRenderer;
		createdRenderer.mount(container);
		buildAxes();
		final observer = new ResizeObserver(() -> resize());
		this.resizeObserver = observer;
		observer.observe(container);
		resize();
		this.interaction = buildInteraction();
	}

	/** Returns the spec the chart is currently rendering. Throws after the chart has been destroyed. */
	@:keep
	public function getSpec():ChartSpec<Tx, Ty> {
		final currentSpec = spec;
		if (currentSpec == null) {
			throw "Chart: no spec is available";
		}
		return currentSpec;
	}

	/**
	 * Replaces the chart definition on the live chart. The new spec is normalized and diffed
	 * with core `SpecDiff`; only the affected layers are re-tick, re-measured or redrawn. Zoom
	 * domains and hidden groups survive where their axis or group still exists, and the renderer
	 * and container stay the same. Calling `update()` after `destroy()` throws.
	 */
	@:keep
	public function update(spec:ChartSpec<Tx, Ty>):Void {
		final currentRenderer = renderer;
		final currentContainer = container;
		if (currentRenderer == null || currentContainer == null) {
			throw "Chart: update() cannot be called after destroy()";
		}
		final previousSpec = this.spec;
		if (previousSpec == spec) {
			resizeContainerIfChanged();
			return;
		}
		final previousNormalized = normalized != null ? normalized : emptyNormalized(previousSpec);
		final newNormalized = normalizeSpec(spec);
		final nextNormalized = newNormalized != null ? newNormalized : emptyNormalized(spec);
		final diff = SpecDiff.diff(previousNormalized, nextNormalized);
		final layoutChanged = !SpecCompare.isSameLayout(previousSpec != null ? previousSpec.layout : null, spec.layout);
		final interactionsChanged = !SpecCompare.isSameInteractions(previousSpec != null ? previousSpec.interactions : null,
			spec.interactions);
		final axisPlan = planAxes(nextNormalized);
		if (!hasTrailChanges(diff) && !diff.legend && !layoutChanged && !interactionsChanged && !axisPlan.hasAnyChanges) {
			this.spec = spec;
			resizeContainerIfChanged();
			return;
		}
		final axesChanged = axisPlan.hasAnyChanges;
		final groupNamesChanged = !SpecCompare.isSameGroupNames(previousNormalized.groupNames, nextNormalized.groupNames);
		final trailChanged = hasTrailChanges(diff);
		canonicalizeTrailAxes(nextNormalized, axisPlan.canonical);
		if (axesChanged) {
			applyAxes(axisPlan, nextNormalized);
		}
		this.spec = spec;
		rebuildTrails(diff, nextNormalized);
		markChangedPairTrails(axisPlan.changedPairs, nextNormalized);
		this.normalized = newNormalized;
		pruneHiddenGroups(nextNormalized);
		if (diff.legend || layoutChanged) {
			rebuildLegend();
		}
		if (interactionsChanged) {
			resetInteraction();
		}
		final isFullRepaint = axesChanged || layoutChanged || groupNamesChanged;
		if (isFullRepaint || trailChanged) {
			redrawAfterUpdate(currentRenderer, isFullRepaint);
		}
		if (!isFullRepaint && diff.legend) {
			redrawLegend(currentRenderer, lastWidth, lastHeight);
		}
		final currentInteraction = interaction;
		if (currentInteraction != null) {
			currentInteraction.refreshHover();
		}
	}

	function redrawLegend(renderer:Renderer, width:Float, height:Float):Void {
		if (width <= 0 || height <= 0) {
			return;
		}
		final frame = measureLayout(renderer, width, height);
		drawLayoutDecorations(renderer, width, frame);
	}

	function redrawAfterUpdate(renderer:Renderer, isFullRepaint:Bool):Void {
		if (resizeContainerIfChanged()) {
			return;
		}
		if (lastWidth <= 0 || lastHeight <= 0) {
			return;
		}
		if (isFullRepaint) {
			repaint(renderer, lastWidth, lastHeight);
			return;
		}
		repaintData(renderer, lastWidth, lastHeight);
	}

	/** Re-reads the container size and repaints the chart. A zero-sized container is ignored. */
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
		lastWidth = width;
		lastHeight = height;
		currentRenderer.size(width, height);
		repaint(currentRenderer, width, height);
	}

	/** Releases the renderer, interaction listeners and resize observer. Calling it twice is safe. */
	@:keep
	public function destroy():Void {
		final currentInteraction = interaction;
		if (currentInteraction != null) {
			currentInteraction.destroy();
			interaction = null;
		}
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
		trails = [];
		trailInvalidations = [];
		container = null;
	}

	/**
	 * Rebuilds the legend from the normalized group registry and palette. A missing or disabled
	 * layout legend clears it, so later draws reserve no space.
	 */
	@:keep
	public function rebuildLegend():Void {
		final currentNormalized = normalized;
		if (currentNormalized == null) {
			legend = null;
			return;
		}
		final layout = currentNormalized.layout;
		final info = layout != null ? layout.legend : null;
		if (info == null || !info.useLegend) {
			legend = null;
			return;
		}
		legend = new Legend(info, currentNormalized.groupNames, currentNormalized.palette);
	}

	function normalizeSpec(spec:ChartSpec<Tx, Ty>):Null<NormalizedChart<Tx, Ty>> {
		if (spec.trails == null || spec.trails.length == 0) {
			return null;
		}
		final normalized = SpecTools.normalize(spec, ColorPalettes.defaultColors);
		for (index => trail in normalized.trails) {
			final source = spec.trails[index];
			if (source != null && source.style == null) {
				source.style = trail.style;
			}
		}
		return normalized;
	}

	function emptyNormalized(spec:Null<ChartSpec<Tx, Ty>>):NormalizedChart<Tx, Ty> {
		final groups:Map<String, Int> = new Map();
		return {
			trails: [],
			groups: groups,
			groupNames: [],
			palette: [],
			layout: spec != null ? spec.layout : null,
			interactions: spec != null && spec.interactions != null ? spec.interactions : []
		};
	}

	static function hasTrailChanges(diff:{trailFlags:Array<Null<Invalidation>>, removed:Array<Int>, legend:Bool}):Bool {
		if (diff.removed.length > 0) {
			return true;
		}
		for (flags in diff.trailFlags) {
			if (flags == null || flags.any()) {
				return true;
			}
		}
		return false;
	}

	function planAxes(nextNormalized:NormalizedChart<Tx, Ty>):AxisPlan {
		final newInfos = collectAxisInfos(nextNormalized);
		final canonical:Map<String, AxisInfo> = new Map();
		for (id => info in newInfos) {
			final oldAxis = axes.get(id);
			canonical.set(id, oldAxis != null ? oldAxis.info : info);
		}
		final pairs = pairOrderOf(nextNormalized);
		final changedPairs:Map<String, Bool> = new Map();
		var hasAnyChanges = false;
		for (pairKey in pairs) {
			final oldLayout = axisLayouts.get(pairKey);
			final desired = axisInfosForPairIn(nextNormalized, pairKey);
			if (desired == null) {
				continue;
			}
			if (oldLayout == null || doPairInfosDiffer(oldLayout.infos, desired)) {
				hasAnyChanges = true;
				changedPairs.set(pairKey, true);
			}
		}
		final oldPrimaryPair = primaryLayout != null ? primaryLayout.pairKey : null;
		final newPrimaryPair = pairs.length > 0 ? pairs[0] : null;
		if (oldPrimaryPair != newPrimaryPair) {
			hasAnyChanges = true;
		}
		for (pairKey in axisLayouts.keys()) {
			if (!pairs.contains(pairKey)) {
				hasAnyChanges = true;
			}
		}
		return {newInfos: newInfos, canonical: canonical, changedPairs: changedPairs, hasAnyChanges: hasAnyChanges};
	}

	function doPairInfosDiffer(current:Array<AxisInfo>, next:Array<AxisInfo>):Bool {
		if (current.length != next.length) {
			return true;
		}
		for (index in 0...next.length) {
			final oldInfo = current[index];
			final newInfo = next[index];
			if (oldInfo.id != newInfo.id) {
				return true;
			}
			final oldOriginal = originalTickInfos.get(oldInfo.id);
			final oldTick = oldOriginal != null ? oldOriginal : oldInfo.tickInfo;
			if (!AxisInfoTools.isSameConfig(oldInfo, newInfo) || !AxisInfoTools.isSameTickInfo(oldTick, newInfo.tickInfo)) {
				return true;
			}
		}
		return false;
	}

	function collectAxisInfos(normalized:NormalizedChart<Tx, Ty>):Map<String, AxisInfo> {
		final infos:Map<String, AxisInfo> = new Map();
		for (trail in normalized.trails) {
			final axisInfos = trail.axisInfo != null ? trail.axisInfo : [];
			for (info in axisInfos) {
				infos.set(info.id, info);
			}
			final value = trail.valueAxisInfo;
			if (value != null) {
				infos.set(value.id, value);
			}
		}
		return infos;
	}

	function canonicalizeTrailAxes(normalized:NormalizedChart<Tx, Ty>, canonical:Map<String, AxisInfo>):Void {
		for (trail in normalized.trails) {
			final axisInfos = trail.axisInfo;
			if (axisInfos != null) {
				trail.axisInfo = axisInfos.map(info -> {
					final mapped = canonical.get(info.id);
					return mapped != null ? mapped : info;
				});
			}
			final value = trail.valueAxisInfo;
			if (value != null) {
				final mappedValue = canonical.get(value.id);
				trail.valueAxisInfo = mappedValue != null ? mappedValue : value;
			}
		}
	}

	function applyAxes(plan:AxisPlan, nextNormalized:NormalizedChart<Tx, Ty>):Void {
		mergeAxisInfos(plan);
		final pairs = pairOrderOf(nextNormalized);
		for (pairKey in pairs) {
			final desired = axisInfosForPairIn(nextNormalized, pairKey);
			if (desired == null) {
				continue;
			}
			final existing = axisLayouts.get(pairKey);
			if (existing == null) {
				axisLayouts.set(pairKey, new AxisLayout(pairKey, desired));
			} else {
				syncLayoutInfos(existing, desired);
			}
		}
		removeUnusedLayouts(pairs);
		rebuildAxisWrappers(pairs);
		updateOriginalDomains(plan);
		applyZoomDomains();
	}

	function mergeAxisInfos(plan:AxisPlan):Void {
		for (id => source in plan.newInfos) {
			final target = plan.canonical.get(id);
			if (target == null || target == source) {
				continue;
			}
			final oldOriginal = originalTickInfos.get(id);
			final oldTick = oldOriginal != null ? oldOriginal : target.tickInfo;
			final tickChanged = !AxisInfoTools.isSameTickInfo(oldTick, source.tickInfo);
			final isZoomed = zoomDomains.exists(id);
			AxisInfoTools.mergeInto(target, source, !isZoomed || tickChanged);
		}
	}

	static function syncLayoutInfos(layout:AxisLayout, desired:Array<AxisInfo>):Void {
		final haveIdsChanged = !isSameAxisIds(layout.infos, desired);
		layout.infos.resize(0);
		for (info in desired) {
			layout.infos.push(info);
		}
		if (haveIdsChanged) {
			layout.axisCalc.ticksPerInfo = [for (_ in layout.infos) []];
		}
	}

	static function isSameAxisIds(current:Array<AxisInfo>, next:Array<AxisInfo>):Bool {
		if (current.length != next.length) {
			return false;
		}
		for (index in 0...current.length) {
			if (current[index].id != next[index].id) {
				return false;
			}
		}
		return true;
	}

	function removeUnusedLayouts(pairs:Array<String>):Void {
		final remove:Array<String> = [];
		for (pairKey in axisLayouts.keys()) {
			if (!pairs.contains(pairKey)) {
				remove.push(pairKey);
			}
		}
		for (pairKey in remove) {
			axisLayouts.remove(pairKey);
		}
	}

	function rebuildAxisWrappers(pairs:Array<String>):Void {
		final slots:Array<{pairKey:String, layout:AxisLayout, info:AxisInfo}> = [];
		for (pairKey in pairs) {
			final layout = axisLayouts.get(pairKey);
			if (layout == null) {
				continue;
			}
			for (info in layout.infos) {
				slots.push({pairKey: pairKey, layout: layout, info: info});
			}
		}
		final newOrder:Array<Axis> = [];
		final activeIds:Map<String, Bool> = new Map();
		for (slot in slots) {
			if (activeIds.exists(slot.info.id)) {
				continue;
			}
			activeIds.set(slot.info.id, true);
			final existing = axes.get(slot.info.id);
			if (existing != null && existing.pairKey == slot.pairKey) {
				newOrder.push(existing);
				continue;
			}
			final axis = new Axis(slot.pairKey, slot.info);
			axis.attach(slot.layout);
			axes.set(slot.info.id, axis);
			newOrder.push(axis);
		}
		final remove:Array<String> = [];
		for (id in axes.keys()) {
			if (!activeIds.exists(id)) {
				remove.push(id);
			}
		}
		for (id in remove) {
			axes.remove(id);
		}
		axisOrder = newOrder;
		primaryLayout = pairs.length > 0 ? axisLayouts.get(pairs[0]) : null;
	}

	function updateOriginalDomains(plan:AxisPlan):Void {
		final activeIds:Map<String, Bool> = new Map();
		for (axis in axisOrder) {
			activeIds.set(axis.info.id, true);
			final source = plan.newInfos.get(axis.info.id);
			final tick = source != null ? source.tickInfo : axis.info.tickInfo;
			if (tick != null) {
				originalTickInfos.set(axis.info.id, tick);
			}
			originalTickMargins.set(axis.info.id, source != null ? source.tickMargin : axis.info.tickMargin);
		}
		pruneMap(originalTickInfos, activeIds);
		pruneMap(originalTickMargins, activeIds);
		pruneMap(zoomDomains, activeIds);
	}

	static function pruneMap<K, V>(map:Map<K, V>, keep:Map<K, Bool>):Void {
		final remove:Array<K> = [];
		for (key in map.keys()) {
			if (!keep.exists(key)) {
				remove.push(key);
			}
		}
		for (key in remove) {
			map.remove(key);
		}
	}

	function applyZoomDomains():Void {
		for (axis in axisOrder) {
			final domain = zoomDomains.get(axis.info.id);
			if (domain != null) {
				axis.setDomain(domain.min, domain.max, DomainEvent.ZoomDomain);
			}
		}
	}

	function rebuildTrails(diff:{trailFlags:Array<Null<Invalidation>>, removed:Array<Int>, legend:Bool},
			nextNormalized:NormalizedChart<Tx, Ty>):Void {
		final currentRenderer = renderer;
		if (currentRenderer == null) {
			return;
		}
		final oldTrails = trails;
		final oldInvalidations = trailInvalidations;
		for (index in diff.removed) {
			if (index < oldTrails.length) {
				oldTrails[index].setHovered(null);
			}
		}
		final newTrails:Array<TrailRenderer<Dynamic, Dynamic>> = [];
		final newInvalidations:Array<Null<Invalidation>> = [];
		for (index => flags in diff.trailFlags) {
			final info = nextNormalized.trails[index];
			final previous = index < oldTrails.length ? oldTrails[index] : null;
			if (flags == null || previous == null) {
				newTrails.push(createTrail(info, index, currentRenderer));
				final pending = new Invalidation();
				pending.mark(InvalidationFlag.Layout);
				newInvalidations.push(pending);
				continue;
			}
			previous.setTrailInfo(info);
			final id = info.id;
			if (id != null) {
				previous.id = id;
			}
			final pending = flags.copy();
			final oldPending = index < oldInvalidations.length ? oldInvalidations[index] : null;
			if (oldPending != null) {
				pending.merge(oldPending);
			}
			newTrails.push(previous);
			newInvalidations.push(pending);
		}
		trails = newTrails;
		trailInvalidations = newInvalidations;
	}

	function markChangedPairTrails(changedPairs:Map<String, Bool>, nextNormalized:NormalizedChart<Tx, Ty>):Void {
		if (!changedPairs.keys().hasNext()) {
			return;
		}
		for (index => info in nextNormalized.trails) {
			final pairKey = pairKeyOf(info);
			if (pairKey == null || !changedPairs.exists(pairKey)) {
				continue;
			}
			final pending = trailInvalidations[index];
			final flags = pending != null ? pending : new Invalidation();
			flags.mark(InvalidationFlag.Axes);
			trailInvalidations[index] = flags;
		}
	}

	function pruneHiddenGroups(nextNormalized:NormalizedChart<Tx, Ty>):Void {
		final remove:Array<String> = [];
		for (group in hiddenGroups.keys()) {
			if (!nextNormalized.groupNames.contains(group)) {
				remove.push(group);
			}
		}
		for (group in remove) {
			hiddenGroups.remove(group);
		}
	}

	function resetInteraction():Void {
		final current = interaction;
		if (current != null) {
			current.destroy();
		}
		interaction = buildInteraction();
	}

	function buildInteraction():InteractionManager {
		final currentNormalized = normalized;
		if (currentNormalized != null) {
			return new InteractionManager(this, eventBus, currentNormalized.interactions);
		}
		final currentSpec = spec;
		final interactions = currentSpec != null && currentSpec.interactions != null ? currentSpec.interactions : [InteractionSpec.Tooltip];
		return new InteractionManager(this, eventBus, interactions);
	}

	function resizeContainerIfChanged():Bool {
		final currentContainer = container;
		if (currentContainer == null) {
			return false;
		}
		final width = currentContainer.clientWidth;
		final height = currentContainer.clientHeight;
		if (width <= 0 || height <= 0 || (width == lastWidth && height == lastHeight)) {
			return false;
		}
		resize();
		return true;
	}

	static function createRenderer(kind:Null<RendererKind>):Renderer {
		final resolvedKind = kind != null ? kind : RendererKind.defaultKind();
		return switch (resolvedKind) {
			case svg: new SvgRenderer();
			case canvas: new CanvasRenderer();
			case webgl: new WebglRenderer();
		}
	}

	function buildAxes():Void {
		final currentNormalized = normalized;
		if (currentNormalized == null) {
			return;
		}
		for (trail in currentNormalized.trails) {
			if (trail.type == pie || trail.type == geo) {
				continue;
			}
			final pairKey = pairKeyOf(trail);
			if (pairKey == null || axisLayouts.exists(pairKey)) {
				continue;
			}
			final infos = axisInfosForPairIn(currentNormalized, pairKey);
			if (infos == null) {
				continue;
			}
			final created = new AxisLayout(pairKey, infos);
			axisLayouts.set(pairKey, created);
			if (primaryLayout == null) {
				primaryLayout = created;
			}
			addAxes(created, infos);
		}
		logOriginalDomains();
	}

	function addAxes(layout:AxisLayout, infos:Array<AxisInfo>):Void {
		for (info in infos) {
			if (axes.exists(info.id)) {
				continue;
			}
			final axis = new Axis(layout.pairKey, info);
			axis.attach(layout);
			axes.set(info.id, axis);
			axisOrder.push(axis);
			final tickInfo = info.tickInfo;
			if (tickInfo != null) {
				originalTickInfos.set(info.id, tickInfo);
				originalTickMargins.set(info.id, info.tickMargin);
			}
		}
	}

	function axisInfosForPairIn(currentNormalized:NormalizedChart<Tx, Ty>, pairKey:String):Null<Array<AxisInfo>> {
		var plot:Null<Array<AxisInfo>> = null;
		var value:Null<AxisInfo> = null;
		for (trail in currentNormalized.trails) {
			if (pairKeyOf(trail) != pairKey) {
				continue;
			}
			if (plot == null) {
				plot = trail.axisInfo;
			}
			if (value == null) {
				value = trail.valueAxisInfo;
			}
		}
		if (plot == null) {
			return null;
		}
		final infos = plot.copy();
		if (value != null && !hasAxis(infos, value.id)) {
			infos.push(value);
		}
		return infos;
	}

	function pairOrderOf(normalized:NormalizedChart<Tx, Ty>):Array<String> {
		final pairs:Array<String> = [];
		for (trail in normalized.trails) {
			if (trail.type == pie || trail.type == geo) {
				continue;
			}
			final pairKey = pairKeyOf(trail);
			if (pairKey != null && !pairs.contains(pairKey)) {
				pairs.push(pairKey);
			}
		}
		return pairs;
	}

	static function hasAxis(infos:Array<AxisInfo>, id:String):Bool {
		for (info in infos) {
			if (info.id == id) {
				return true;
			}
		}
		return false;
	}

	static function pairKeyOf<TrailX, TrailY>(trail:TrailInfo<TrailX, TrailY>):Null<String> {
		final infos = trail.axisInfo;
		if (infos == null || infos.length < 2) {
			return null;
		}
		return infos[0].id + "|" + infos[1].id;
	}

	function logOriginalDomains():Void {
		for (axis in axisOrder) {
			final domain = domainOf(originalTickInfos.get(axis.info.id));
			if (domain == null) {
				continue;
			}
			trace('hxchart-js axis "${axis.info.id}" original domain: ${domain.min} .. ${domain.max}');
		}
	}

	/** The normalized domain of an axis; zoom-out is bounded by this span and pan is clamped to it. */
	@:keep
	public function originalDomainOf(axisId:String):Null<{min:Float, max:Float}> {
		return domainOf(originalTickInfos.get(axisId));
	}

	/**
	 * Sets one axis' domain and re-renders. A domain within a relative 1e-9 of the original span restores
	 * the original ticks and drops the zoom entry; the grown gutter is kept. A domain equal to the current
	 * one is a no-op.
	 */
	@:keep
	public function setZoomDomain(axisId:String, min:Float, max:Float, ?event:DomainEvent = DomainEvent.ZoomDomain):Void {
		final axis = axes.get(axisId);
		if (axis == null) {
			return;
		}
		final original = originalDomainOf(axisId);
		if (original != null && isAtOriginalDomain(min, max, original)) {
			if (!zoomDomains.exists(axisId)) {
				return;
			}
			zoomDomains.remove(axisId);
			restoreOriginalTickInfo(axisId);
			markTrailInvalidations(InvalidationFlag.Axes);
			resize();
			return;
		}
		final current = domainOf(axis.info.tickInfo);
		if (current != null && current.min == min && current.max == max) {
			return;
		}
		zoomDomains.set(axisId, {min: min, max: max});
		axis.setDomain(min, max, event);
		markTrailInvalidations(InvalidationFlag.Axes);
		resize();
	}

	/** Restores every axis' original ticks and margins, clears zoom, and re-renders when anything changed. */
	@:keep
	public function resetZoom():Void {
		var changed = false;
		for (axis in axisOrder) {
			final info = axis.info;
			final original = originalTickInfos.get(info.id);
			final originalMargin = originalTickMargins.get(info.id);
			if (original != null && info.tickInfo != original) {
				changed = true;
			}
			if (originalMargin != null && info.tickMargin != originalMargin) {
				changed = true;
			}
			if (original != null) {
				info.tickInfo = original;
			}
			if (originalMargin != null) {
				info.tickMargin = originalMargin;
			}
		}
		final hadZoom = zoomDomains.keys().hasNext();
		zoomDomains.clear();
		if (hadZoom || changed) {
			markTrailInvalidations(InvalidationFlag.Axes);
			resize();
		}
	}

	/**
	 * Flips a group's hidden state, redraws the chart with that state and re-evaluates the hover
	 * under the pointer. Zoom domains and tick margins are left unchanged.
	 */
	@:keep
	public function toggleGroup(group:String):Void {
		if (hiddenGroups.exists(group)) {
			hiddenGroups.remove(group);
		} else {
			hiddenGroups.set(group, true);
		}
		markTrailInvalidations(InvalidationFlag.Layout);
		resize();
		final currentInteraction = interaction;
		if (currentInteraction != null) {
			currentInteraction.refreshHover();
		}
	}

	function restoreOriginalTickInfo(axisId:String):Void {
		final axis = axes.get(axisId);
		if (axis == null) {
			return;
		}
		final original = originalTickInfos.get(axisId);
		if (original != null) {
			axis.info.tickInfo = original;
		}
	}

	static function isAtOriginalDomain(min:Float, max:Float, original:{min:Float, max:Float}):Bool {
		final tolerance = (original.max - original.min) * ORIGINAL_DOMAIN_EPSILON;
		return Math.abs(min - original.min) <= tolerance && Math.abs(max - original.max) <= tolerance;
	}

	function markTrailInvalidations(flag:InvalidationFlag):Void {
		for (index in 0...trailInvalidations.length) {
			final pending = trailInvalidations[index];
			final flags = pending != null ? pending : new Invalidation();
			flags.mark(flag);
			trailInvalidations[index] = flags;
		}
	}

	static function domainOf(tickInfo:Null<TickInfo>):Null<{min:Float, max:Float}> {
		if (tickInfo == null) {
			return null;
		}
		if (Std.isOfType(tickInfo, NumericTickInfo)) {
			final numeric = cast(tickInfo, NumericTickInfo);
			return {min: numeric.min, max: numeric.max};
		}
		if (Std.isOfType(tickInfo, DateTickInfo)) {
			final dated = cast(tickInfo, DateTickInfo);
			final minDate = dated.min;
			final maxDate = dated.max;
			if (minDate == null || maxDate == null) {
				return null;
			}
			return {min: minDate.getTime(), max: maxDate.getTime()};
		}
		return null;
	}

	function repaint(renderer:Renderer, width:Float, height:Float):Void {
		final frame = measureLayout(renderer, width, height);
		refreshLayouts(frame.area);
		final didGrowGutters = growGutters(renderer);
		if (didGrowGutters) {
			refreshLayouts(frame.area);
		}
		final layout = primaryLayout;
		if (layout != null) {
			plotRect = plotRectOf(layout);
			coreCoordinateSystem = coreSpanOf(layout);
		} else {
			plotRect = frame.area;
			coreCoordinateSystem = new CoordinateSystem();
		}
		drawAxisOverlay(renderer);
		drawDataLayer(renderer, width, height, didGrowGutters);
		drawLayoutDecorations(renderer, width, frame);
		clearLayer(renderer, Layer.hover);
	}

	function repaintData(renderer:Renderer, width:Float, height:Float):Void {
		drawDataLayer(renderer, width, height, false);
		clearLayer(renderer, Layer.hover);
	}

	function drawDataLayer(renderer:Renderer, width:Float, height:Float, axesMoved:Bool):Void {
		ensureTrails(renderer);
		renderer.beginLayer(Layer.data);
		drawFrame(renderer, plotRect, width, height);
		for (axis in axisOrder) {
			axis.drawGridlines(renderer, plotRect);
		}
		drawTrails(axesMoved);
		renderer.endLayer();
	}

	function measureLayout(renderer:Renderer, width:Float, height:Float):LayoutFrame {
		final titleHeight = measureChartTitleHeight(renderer);
		final area:PlotRect = {x: 0, y: titleHeight, width: width, height: Math.max(0, height - titleHeight)};
		final currentLegend = legend;
		if (currentLegend == null) {
			return {area: area, legendPanel: null};
		}
		currentLegend.setMaxWidth(Math.max(0, width - 2 * LEGEND_MARGIN));
		final size = currentLegend.measure(renderer);
		final panel = placeLegend(currentLegend.position, size, width, titleHeight, height);
		return {area: reserveLegend(area, panel, currentLegend.position), legendPanel: panel};
	}

	static function placeLegend(position:LegendPosition, size:{width:Float, height:Float}, width:Float, titleHeight:Float,
			height:Float):PlotRect {
		final centeredX = Math.max(LEGEND_MARGIN, (width - size.width) / 2);
		final centeredY = titleHeight + Math.max(0, (height - titleHeight - size.height) / 2);
		return switch position {
			case left: {x: LEGEND_MARGIN, y: centeredY, width: size.width, height: size.height};
			case right: {x: width - LEGEND_MARGIN - size.width, y: centeredY, width: size.width, height: size.height};
			case top: {x: centeredX, y: titleHeight + LEGEND_MARGIN, width: size.width, height: size.height};
			case bottom: {x: centeredX, y: height - LEGEND_MARGIN - size.height, width: size.width, height: size.height};
			case Point(x, y, _): {x: x, y: y, width: size.width, height: size.height};
		}
	}

	static function reserveLegend(area:PlotRect, panel:PlotRect, position:LegendPosition):PlotRect {
		return switch position {
			case left: {
				final x = panel.x + panel.width + LEGEND_MARGIN;
				{x: x, y: area.y, width: Math.max(0, area.x + area.width - x), height: area.height};
			}
			case right:
				{x: area.x, y: area.y, width: Math.max(0, panel.x - LEGEND_MARGIN - area.x), height: area.height};
			case top: {
				final y = panel.y + panel.height + LEGEND_MARGIN;
				{x: area.x, y: y, width: area.width, height: Math.max(0, area.y + area.height - y)};
			}
			case bottom:
				{x: area.x, y: area.y, width: area.width, height: Math.max(0, area.height - panel.height - 2 * LEGEND_MARGIN)};
			case Point(_, _, _):
				area;
		}
	}

	function measureChartTitleHeight(renderer:Renderer):Float {
		final title = chartTitle();
		final subTitle = chartSubTitle();
		final hasTitle = hasText(title);
		final hasSubTitle = hasText(subTitle);
		if (!hasTitle && !hasSubTitle) {
			return 0;
		}
		var height = TITLE_TOP_MARGIN;
		if (hasTitle) {
			height += renderer.measureText(title, TextStyle.TITLE_SIZE).height;
		}
		if (hasTitle && hasSubTitle) {
			height += TITLE_GAP;
		}
		if (hasSubTitle) {
			height += renderer.measureText(subTitle, TextStyle.SUBTITLE_SIZE).height;
		}
		return height + TITLE_BOTTOM_GAP;
	}

	function currentLayout():Null<LayoutSpec> {
		final currentSpec = spec;
		return currentSpec != null ? currentSpec.layout : null;
	}

	function chartTitle():Null<String> {
		final layout = currentLayout();
		final title = layout != null ? layout.title : null;
		return title != null ? title.text : null;
	}

	function chartSubTitle():Null<String> {
		final layout = currentLayout();
		final subTitle = layout != null ? layout.subTitle : null;
		return subTitle != null ? subTitle.text : null;
	}

	function drawLayoutDecorations(renderer:Renderer, width:Float, frame:LayoutFrame):Void {
		renderer.beginLayer(Layer.layout);
		drawChartTitle(renderer, width);
		final currentLegend = legend;
		final panel = frame.legendPanel;
		if (currentLegend != null && panel != null) {
			currentLegend.hiddenGroups = hiddenGroups;
			currentLegend.draw(renderer, panel);
		}
		renderer.endLayer();
	}

	function drawChartTitle(renderer:Renderer, width:Float):Void {
		final title = chartTitle();
		final subTitle = chartSubTitle();
		final hasTitle = hasText(title);
		final hasSubTitle = hasText(subTitle);
		if (!hasTitle && !hasSubTitle) {
			return;
		}
		final centerX = width / 2;
		var y = TITLE_TOP_MARGIN;
		if (hasTitle) {
			renderer.text(centerX, y, title, TextStyle.TITLE_SIZE, ChartTheme.textColor, TextAlign.middle, TextBaseline.top);
			y += renderer.measureText(title, TextStyle.TITLE_SIZE).height;
			if (hasSubTitle) {
				y += TITLE_GAP;
			}
		}
		if (hasSubTitle) {
			renderer.text(centerX, y, subTitle, TextStyle.SUBTITLE_SIZE, ChartTheme.textColor, TextAlign.middle, TextBaseline.top);
		}
	}

	static function hasText(value:Null<String>):Bool {
		return value != null && value.length > 0;
	}

	function refreshLayouts(area:PlotRect):Void {
		for (pairKey => layout in axisLayouts) {
			layout.setSize(area.width, area.height, area.x, area.y);
			layout.refresh();
		}
		for (axis in axisOrder) {
			axis.refresh();
		}
	}

	function growGutters(renderer:Renderer):Bool {
		final reference = primaryLayout;
		if (reference == null || reference.width < MINIMUM_AXIS_CHART_SIZE || reference.height < MINIMUM_AXIS_CHART_SIZE) {
			return false;
		}
		var changed = false;
		for (axis in axisOrder) {
			final layout = axisLayouts.get(axis.pairKey);
			if (layout == null) {
				continue;
			}
			final measured = axis.measure(renderer);
			if (axis.info.isValueAxis()) {
				changed = growEndMargin(layout, measured.endThickness) || changed;
				continue;
			}
			if (axis.info.rotation != 0 && axis.info.rotation != 90) {
				continue;
			}
			changed = growNearMargin(layout, axis.info.rotation, measured.thickness) || changed;
		}
		return changed;
	}

	static function growNearMargin(layout:AxisLayout, rotation:Int, neededPixels:Float):Bool {
		final perpendicular = layout.plotAxis(rotation == 0 ? 90 : 0);
		final zero = layout.zeroPoint();
		if (perpendicular == null || zero == null) {
			return false;
		}
		final dimension = rotation == 0 ? layout.height : layout.width;
		final neededCore = marginFor(neededPixels, dimension);
		final zeroOffset = rotation == 0 ? zero.y : zero.x;
		if (zeroOffset >= neededCore - MARGIN_TOLERANCE || perpendicular.tickMargin >= neededCore) {
			return false;
		}
		perpendicular.tickMargin = neededCore;
		return true;
	}

	static function growEndMargin(layout:AxisLayout, neededPixels:Float):Bool {
		final horizontal = layout.plotAxis(0);
		if (horizontal == null) {
			return false;
		}
		final neededCore = marginFor(neededPixels, layout.width);
		final endMargin = horizontal.endMargin;
		final current = endMargin != null ? endMargin : horizontal.tickMargin;
		if (neededCore <= current + MARGIN_TOLERANCE) {
			return false;
		}
		horizontal.endMargin = neededCore;
		return true;
	}

	static function marginFor(neededPixels:Float, dimension:Float):Float {
		if (dimension <= 0) {
			return 0;
		}
		return Math.min(neededPixels / dimension * MAX_PERCENT, AxisTools.MAX_TICK_MARGIN);
	}

	static function plotRectOf(layout:AxisLayout):PlotRect {
		final span = plotSpanOf(layout);
		if (span == null) {
			return {x: layout.x, y: layout.y, width: layout.width, height: layout.height};
		}
		final left = layout.x + layout.width * (span.xStart.x + span.xInfo.tickMargin) / MAX_PERCENT;
		final right = layout.x + layout.width * (span.xStart.x + span.xLength - span.xInfo.farTickMargin()) / MAX_PERCENT;
		final top = layout.y + layout.height - layout.height * (span.yStart.y + span.yLength - span.yInfo.farTickMargin()) / MAX_PERCENT;
		final bottom = layout.y + layout.height - layout.height * (span.yStart.y + span.yInfo.tickMargin) / MAX_PERCENT;
		return {
			x: left,
			y: top,
			width: Math.max(MINIMUM_EXTENT, right - left),
			height: Math.max(MINIMUM_EXTENT, bottom - top)
		};
	}

	static function coreSpanOf(layout:AxisLayout):CoordinateSystem {
		final span = new CoordinateSystem();
		final plotSpan = plotSpanOf(layout);
		if (plotSpan == null) {
			return span;
		}
		span.start = new Point(plotSpan.xStart.x + plotSpan.xInfo.tickMargin, plotSpan.yStart.y + plotSpan.yInfo.tickMargin);
		span.end = new Point(plotSpan.xStart.x + plotSpan.xLength - plotSpan.xInfo.farTickMargin(),
			plotSpan.yStart.y + plotSpan.yLength - plotSpan.yInfo.farTickMargin());
		return span;
	}

	static function plotSpanOf(layout:AxisLayout):Null<PlotSpan> {
		final xInfo = layout.plotAxis(0);
		final yInfo = layout.plotAxis(90);
		if (xInfo == null || yInfo == null) {
			return null;
		}
		final xStart = xInfo.start;
		final yStart = yInfo.start;
		final xLength = xInfo.length;
		final yLength = yInfo.length;
		if (xStart == null || yStart == null || xLength == null || yLength == null) {
			return null;
		}
		return {
			xInfo: xInfo,
			yInfo: yInfo,
			xStart: xStart,
			yStart: yStart,
			xLength: xLength,
			yLength: yLength
		};
	}

	function drawAxisOverlay(renderer:Renderer):Void {
		renderer.beginLayer(Layer.axisOverlay);
		for (axis in axisOrder) {
			axis.draw(renderer);
		}
		renderer.endLayer();
	}

	function ensureTrails(renderer:Renderer):Void {
		final currentNormalized = normalized;
		if (currentNormalized == null) {
			return;
		}
		for (index => info in currentNormalized.trails) {
			if (index < trails.length) {
				continue;
			}
			trails.push(createTrail(info, index, renderer));
			trailInvalidations.push(null);
		}
	}

	function createTrail(info:TrailInfo<Tx, Ty>, index:Int, renderer:Renderer):TrailRenderer<Dynamic, Dynamic> {
		final id = info.id != null ? info.id : 'trail_$index';
		final dynamicInfo:TrailInfo<Dynamic, Dynamic> = cast info;
		final frameProvider:() -> TrailFrame = () -> ({
			plotRect: plotRect,
			coreCoordinateSystem: coreCoordinateSystem
		});
		final trail:TrailRenderer<Dynamic, Dynamic> = switch (info.type) {
			case scatter | line:
				new Scatter(dynamicInfo, axisLayoutFor(info), renderer, frameProvider, id);
			case bar:
				new Bar(dynamicInfo, axisLayoutFor(info), renderer, frameProvider, id);
			case voteBar:
				new VoteBar(dynamicInfo, axisLayoutFor(info), renderer, frameProvider, id);
			case pie:
				new Pie(dynamicInfo, renderer, frameProvider, id);
			case geo:
				new Geo(dynamicInfo, renderer, frameProvider, id);
		}
		trail.hiddenGroups = hiddenGroups;
		return trail;
	}

	function axisLayoutFor(info:TrailInfo<Tx, Ty>):AxisLayout {
		final pairKey = pairKeyOf(info);
		final layout = pairKey != null ? axisLayouts.get(pairKey) : null;
		if (layout == null) {
			throw 'Chart: no axis layout for trail "${info.id}"';
		}
		return layout;
	}

	function drawTrails(axesMoved:Bool):Void {
		for (index => trail in trails) {
			trail.refresh(flagsFor(index, axesMoved));
			trailInvalidations[index] = null;
		}
	}

	function flagsFor(index:Int, axesMoved:Bool):Invalidation {
		final pending = trailInvalidations[index];
		final flags = pending != null ? pending.copy() : new Invalidation();
		flags.mark(InvalidationFlag.Layout);
		if (axesMoved) {
			flags.mark(InvalidationFlag.Axes);
		}
		return flags;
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
