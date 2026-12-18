package hxchart.js.interaction;

import hxchart.core.events.ChartEvent;
import hxchart.core.events.EventBus;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.interaction.ZoomTools;
import hxchart.core.spec.InteractionSpec;
import hxchart.core.tickinfo.DateTickInfo;
import hxchart.core.tickinfo.DomainEvent;
import hxchart.core.tickinfo.NumericTickInfo;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;
import hxchart.core.utils.Utils;
import hxchart.js.axis.Axis;
import hxchart.js.plot.Chart;
import hxchart.js.trails.TrailRenderer;
import hxchart.js.utils.ConvertCoords;
import js.html.AddEventListenerOptions;
import js.html.MouseEvent;
import js.html.Node;
import js.html.PointerEvent;
import js.html.WheelEvent;

private typedef PickHit = {
	renderer:TrailRenderer<Dynamic, Dynamic>,
	pick:PickResult<Dynamic, Dynamic>
};

private typedef Domain = {
	min:Float,
	max:Float
};

private typedef ZoomChange = {
	axis:Axis,
	domain:Domain
};

/**
 * Turns pointer input on a chart's container into picks: converts the pointer to core
 * coordinates, asks every trail's renderer for a hit (topmost trail first), moves the hover
 * highlight, shows the tooltip and dispatches typed `ChartEvent`s. The listeners live here, not in
 * the trail renderers, and the interaction spec decides whether a tooltip is shown.
 */
class InteractionManager {
	static final DEFAULT_DATE_FORMAT:String = "%Y-%m-%d";
	static final DEFAULT_GROUP_NAME:String = "1";
	static final INTERPOLATED_PRECISION:Int = 2;
	static final ZOOM_STEP:Float = 1.15;
	static final ZOOM_OVERSHOOT:Float = 0.05;
	static final MIN_SPAN_FRACTION:Float = 0.0001;
	static final DOUBLE_CLICK_MS:Float = 350;
	static final DOUBLE_CLICK_DISTANCE:Float = 4;
	static final WHEEL_ZOOM_RATE:Float = 0.0015;
	static final WHEEL_MODE_LINE:Int = 1;
	static final WHEEL_MODE_PAGE:Int = 2;
	static final WHEEL_LINE_SCALE:Float = 16;
	static final WHEEL_PAGE_SCALE:Float = 400;
	static final PIXEL_MODE_SCALE:Float = 1;
	static final VERTICAL_ROTATION:Int = 90;
	static final PRIMARY_BUTTON:Int = 0;
	static final GRAB_CURSOR:String = "grab";
	static final GRABBING_CURSOR:String = "grabbing";

	final chart:Chart<Dynamic, Dynamic>;
	final bus:EventBus<Dynamic, Dynamic>;
	final tooltip:Null<Tooltip>;
	final handlePointerMove:PointerEvent->Void;
	final handlePointerLeave:PointerEvent->Void;
	final handlePointerDown:PointerEvent->Void;
	final handlePointerEnd:PointerEvent->Void;
	final handleWheel:WheelEvent->Void;
	final handleClick:MouseEvent->Void;

	var currentOwner:Null<TrailRenderer<Dynamic, Dynamic>>;
	var currentPick:Null<PickResult<Dynamic, Dynamic>>;
	var currentContent:Null<Node>;
	var zoomEnabled:Bool = false;
	var zoomAxes:Null<Array<String>> = null;
	var dragging:Bool = false;
	var dragMoved:Bool = false;
	var suppressClick:Bool = false;
	var dragStartLocal:Null<Point>;
	var dragStartDomains:Map<String, Domain> = new Map();
	var lastMouse:Null<Point>;
	var lastClickTime:Float = 0;
	var lastClickLocal:Null<Point>;

	public function new(chart:Chart<Dynamic, Dynamic>, bus:EventBus<Dynamic, Dynamic>, interactions:Array<InteractionSpec>) {
		this.chart = chart;
		this.bus = bus;
		tooltip = interactions.contains(InteractionSpec.Tooltip) ? new Tooltip(chart.container) : null;
		for (interaction in interactions) {
			switch (interaction) {
				case Zoom(axes):
					zoomEnabled = true;
					zoomAxes = axes;
				case _:
			}
		}
		handlePointerMove = event -> movePointer(localPosition(event));
		handlePointerLeave = _ -> leaveChart();
		handlePointerDown = onPointerDown;
		handlePointerEnd = onPointerEnd;
		handleWheel = onWheel;
		handleClick = event -> clickAt(localPosition(event));
		chart.container.addEventListener("pointermove", handlePointerMove);
		chart.container.addEventListener("pointerleave", handlePointerLeave);
		chart.container.addEventListener("click", handleClick);
		if (!zoomEnabled) {
			return;
		}
		chart.container.style.cursor = GRAB_CURSOR;
		chart.container.addEventListener("pointerdown", handlePointerDown);
		chart.container.addEventListener("pointerup", handlePointerEnd);
		chart.container.addEventListener("pointercancel", handlePointerEnd);
		final wheelOptions:AddEventListenerOptions = {passive: false};
		chart.container.addEventListener("wheel", handleWheel, wheelOptions);
	}

	/** Unregisters the listeners and removes the tooltip; called by the chart on destroy. */
	public function destroy():Void {
		chart.container.removeEventListener("pointermove", handlePointerMove);
		chart.container.removeEventListener("pointerleave", handlePointerLeave);
		chart.container.removeEventListener("click", handleClick);
		chart.container.removeEventListener("pointerdown", handlePointerDown);
		chart.container.removeEventListener("pointerup", handlePointerEnd);
		chart.container.removeEventListener("pointercancel", handlePointerEnd);
		chart.container.removeEventListener("wheel", handleWheel);
		if (zoomEnabled) {
			chart.container.style.cursor = "";
		}
		final currentTooltip = tooltip;
		if (currentTooltip != null) {
			currentTooltip.destroy();
		}
		currentOwner = null;
		currentPick = null;
		currentContent = null;
	}

	function updateHover(local:Point, forceRedraw:Bool = false):Void {
		final found = pickAt(local);
		if (found == null) {
			if (currentOwner != null) {
				clearHover();
				bus.dispatch(ChartEvent.Leave);
			}
			return;
		}
		final isNew = forceRedraw || found.renderer != currentOwner || !pickEquals(currentPick, found.pick);
		if (isNew) {
			applyHover(found.renderer, found.pick);
		}
		bus.dispatch(ChartEvent.Hover(found.pick));
		final currentTooltip = tooltip;
		if (currentTooltip == null) {
			return;
		}
		if (isNew) {
			currentContent = contentFor(found.renderer, found.pick);
		}
		final content = currentContent;
		if (content != null) {
			currentTooltip.show(local.x, local.y, content);
		}
	}

	function leaveChart():Void {
		if (dragging) {
			final wasDrag = dragMoved;
			dragging = false;
			dragMoved = false;
			dragStartLocal = null;
			dragStartDomains = new Map();
			suppressClick = wasDrag;
			chart.container.style.cursor = GRAB_CURSOR;
		}
		lastMouse = null;
		clearHover();
		bus.dispatch(ChartEvent.Leave);
	}

	function clickAt(local:Point):Void {
		if (suppressClick) {
			suppressClick = false;
			return;
		}
		final legendGroup = legendGroupAt(local);
		if (legendGroup != null) {
			chart.toggleGroup(legendGroup);
			bus.dispatch(ChartEvent.LegendToggle(legendGroup));
			return;
		}
		if (zoomEnabled && recordDoubleClick(local)) {
			resetZoom();
			return;
		}
		final found = pickAt(local);
		if (found == null) {
			return;
		}
		bus.dispatch(ChartEvent.Click(found.pick));
		final events = found.renderer.trailInfo.events;
		if (events == null || events.onClick == null) {
			return;
		}
		events.onClick(found.renderer.buildEventObject(found.pick));
	}

	function legendGroupAt(local:Point):Null<String> {
		final currentLegend = chart.legend;
		return currentLegend != null ? currentLegend.hit(local) : null;
	}

	function recordDoubleClick(local:Point):Bool {
		final now = Date.now().getTime();
		final previous = lastClickLocal;
		final isDouble = previous != null && now - lastClickTime <= DOUBLE_CLICK_MS
			&& Math.abs(local.x - previous.x) <= DOUBLE_CLICK_DISTANCE && Math.abs(local.y - previous.y) <= DOUBLE_CLICK_DISTANCE;
		if (isDouble) {
			lastClickTime = 0;
			lastClickLocal = null;
			return true;
		}
		lastClickTime = now;
		lastClickLocal = local;
		return false;
	}

	function applyHover(renderer:TrailRenderer<Dynamic, Dynamic>, pick:PickResult<Dynamic, Dynamic>):Void {
		final previous = currentOwner;
		currentOwner = renderer;
		currentPick = pick;
		for (trail in chart.trails) {
			trail.setHovered(trail == renderer ? pick : null);
		}
		if (previous != null && previous != renderer) {
			previous.setHovered(null);
			previous.redrawHover();
		}
		renderer.redrawHover();
	}

	function clearHover():Void {
		final owner = currentOwner;
		for (trail in chart.trails) {
			trail.setHovered(null);
		}
		if (owner != null) {
			owner.setHovered(null);
		}
		currentOwner = null;
		currentPick = null;
		currentContent = null;
		if (owner != null) {
			owner.redrawHover();
		}
		final currentTooltip = tooltip;
		if (currentTooltip != null) {
			currentTooltip.hide();
		}
	}

	function pickAt(local:Point):Null<PickHit> {
		final plot = chart.plotRect;
		if (plot.width <= 0 || plot.height <= 0) {
			return null;
		}
		final core = ConvertCoords.convertToCore(chart.coreCoordinateSystem, plot, local);
		final scale = corePerPixel();
		var index = chart.trails.length - 1;
		while (index >= 0) {
			final renderer = chart.trails[index];
			final pick = renderer.pick(local, core, scale);
			if (pick != null) {
				return {renderer: renderer, pick: pick};
			}
			index--;
		}
		return null;
	}

	function corePerPixel():Float {
		final plot = chart.plotRect;
		if (plot.width <= 0) {
			return 0;
		}
		final span = chart.coreCoordinateSystem;
		return (span.end.x - span.start.x) / plot.width;
	}

	function localPosition(event:MouseEvent):Point {
		final rect = chart.container.getBoundingClientRect();
		return new Point(event.clientX - rect.left, event.clientY - rect.top);
	}

	function movePointer(local:Point):Void {
		lastMouse = local;
		if (dragging) {
			panTo(local);
			return;
		}
		updateHover(local);
	}

	function onPointerDown(event:PointerEvent):Void {
		if (event.button != PRIMARY_BUTTON) {
			return;
		}
		final local = localPosition(event);
		lastMouse = local;
		suppressClick = false;
		if (legendGroupAt(local) != null) {
			return;
		}
		dragging = true;
		dragMoved = false;
		dragStartLocal = local;
		dragStartDomains = new Map();
		for (axis in zoomableAxes()) {
			final domain = currentDomainOf(axis);
			if (domain != null) {
				dragStartDomains.set(axis.info.id, domain);
			}
		}
		chart.container.style.cursor = GRABBING_CURSOR;
	}

	function onPointerEnd(_:PointerEvent):Void {
		if (!dragging) {
			return;
		}
		final wasDrag = dragMoved;
		dragging = false;
		dragMoved = false;
		dragStartLocal = null;
		dragStartDomains = new Map();
		suppressClick = wasDrag;
		chart.container.style.cursor = GRAB_CURSOR;
		if (wasDrag) {
			refreshHover();
		}
	}

	function onWheel(event:WheelEvent):Void {
		event.preventDefault();
		if (dragging || !zoomEnabled) {
			return;
		}
		final local = localPosition(event);
		lastMouse = local;
		final factor = Math.exp(event.deltaY * wheelModeScale(event.deltaMode) * WHEEL_ZOOM_RATE);
		if (factor == 1) {
			return;
		}
		zoomAround(local, factor);
	}

	static function wheelModeScale(deltaMode:Int):Float {
		if (deltaMode == WHEEL_MODE_LINE) {
			return WHEEL_LINE_SCALE;
		}
		if (deltaMode == WHEEL_MODE_PAGE) {
			return WHEEL_PAGE_SCALE;
		}
		return PIXEL_MODE_SCALE;
	}

	function zoomAround(local:Point, factor:Float):Void {
		final changes = zoomChangesFor(local, factor);
		for (change in changes) {
			applyDomain(change.axis, change.domain, DomainEvent.ZoomDomain);
		}
		if (changes.length > 0) {
			refreshHover();
		}
	}

	function zoomChangesFor(local:Point, factor:Float):Array<ZoomChange> {
		final changes:Array<ZoomChange> = [];
		for (axis in zoomableAxes()) {
			final original = chart.originalDomainOf(axis.info.id);
			final domain = currentDomainOf(axis);
			if (original == null || domain == null) {
				continue;
			}
			final minSpan = (original.max - original.min) * MIN_SPAN_FRACTION;
			if (factor < 1 && domain.max - domain.min <= minSpan) {
				continue;
			}
			final anchor = valueAt(axis, domain, local);
			final zoomed = ZoomTools.newDomain(domain.min, domain.max, anchor, factor);
			final clamped = ZoomTools.clampZoom(zoomed.min, zoomed.max, original.min, original.max, minSpan, ZOOM_OVERSHOOT);
			if (sameDomain(domain, clamped)) {
				continue;
			}
			changes.push({axis: axis, domain: clamped});
		}
		return changes;
	}

	function panTo(local:Point):Void {
		final start = dragStartLocal;
		if (start == null || (local.x == start.x && local.y == start.y)) {
			return;
		}
		if (!dragMoved) {
			dragMoved = true;
			lastClickLocal = null;
			lastClickTime = 0;
			clearHover();
		}
		final changes = panChanges(start, local);
		for (change in changes) {
			applyDomain(change.axis, change.domain, DomainEvent.PanDomain);
		}
	}

	function panChanges(start:Point, local:Point):Array<ZoomChange> {
		final changes:Array<ZoomChange> = [];
		final plot = chart.plotRect;
		if (plot.width <= 0 || plot.height <= 0) {
			return changes;
		}
		for (axis in zoomableAxes()) {
			final startDomain = dragStartDomains.get(axis.info.id);
			final original = chart.originalDomainOf(axis.info.id);
			if (startDomain == null || original == null) {
				continue;
			}
			final span = startDomain.max - startDomain.min;
			final offset = axis.info.rotation == VERTICAL_ROTATION
				? (local.y - start.y) * span / plot.height
				: -(local.x - start.x) * span / plot.width;
			final panned = ZoomTools.panDomain(startDomain.min, startDomain.max, offset);
			final clamped = ZoomTools.clampPan(panned.min, panned.max, original.min, original.max, ZOOM_OVERSHOOT);
			final current = currentDomainOf(axis);
			if (current != null && sameDomain(current, clamped)) {
				continue;
			}
			changes.push({axis: axis, domain: clamped});
		}
		return changes;
	}

	function applyDomain(axis:Axis, domain:Domain, event:DomainEvent):Void {
		final before = currentDomainOf(axis);
		chart.setZoomDomain(axis.info.id, domain.min, domain.max, event);
		final after = currentDomainOf(axis);
		if (after != null && !sameDomain(before, after)) {
			bus.dispatch(ChartEvent.Zoom(axis.info.id, after.min, after.max));
		}
	}

	function resetZoom():Void {
		final axes = zoomableAxes();
		final before:Array<Null<Domain>> = [];
		for (axis in axes) {
			before.push(currentDomainOf(axis));
		}
		chart.resetZoom();
		for (index => axis in axes) {
			final after = currentDomainOf(axis);
			if (after != null && !sameDomain(before[index], after)) {
				bus.dispatch(ChartEvent.Zoom(axis.info.id, after.min, after.max));
			}
		}
		refreshHover();
	}

	/** Re-evaluates the hover under the last pointer position, redrawing its highlight and tooltip. */
	public function refreshHover():Void {
		final local = lastMouse;
		if (local == null || dragging) {
			return;
		}
		updateHover(local, true);
	}

	function zoomableAxes():Array<Axis> {
		final result:Array<Axis> = [];
		for (axis in chart.axes) {
			if (axis.info.type != linear && axis.info.type != date) {
				continue;
			}
			if (zoomAxes != null && !zoomAxes.contains(axis.info.id)) {
				continue;
			}
			result.push(axis);
		}
		return result;
	}

	function currentDomainOf(axis:Axis):Null<Domain> {
		final tickInfo = axis.info.tickInfo;
		if (Std.isOfType(tickInfo, NumericTickInfo)) {
			final numeric = cast(tickInfo, NumericTickInfo);
			return {min: numeric.min, max: numeric.max};
		}
		if (Std.isOfType(tickInfo, DateTickInfo)) {
			final dated = cast(tickInfo, DateTickInfo);
			if (dated.min == null || dated.max == null) {
				return null;
			}
			return {min: dated.min.getTime(), max: dated.max.getTime()};
		}
		return null;
	}

	function valueAt(axis:Axis, domain:Domain, local:Point):Float {
		final tickSpan = axis.info.tickSpanLength();
		final start = axis.info.start;
		if (tickSpan <= 0 || start == null) {
			return domain.min;
		}
		final core = ConvertCoords.convertToCore(chart.coreCoordinateSystem, chart.plotRect, local);
		final along = axis.info.rotation == VERTICAL_ROTATION
			? core.y - (start.y + axis.info.tickMargin)
			: core.x - (start.x + axis.info.tickMargin);
		return domain.min + along / tickSpan * (domain.max - domain.min);
	}

	static function sameDomain(first:Null<Domain>, second:Null<Domain>):Bool {
		if (first == null || second == null) {
			return first == second;
		}
		return first.min == second.min && first.max == second.max;
	}

	function contentFor(renderer:TrailRenderer<Dynamic, Dynamic>, pick:PickResult<Dynamic, Dynamic>):Node {
		final info = renderer.trailInfo;
		final custom = customContent(info, renderer.buildEventObject(pick));
		if (custom != null) {
			return custom;
		}
		final isInterpolated = pick.interpolated == true;
		final xText = formatValue(pick.values.x, dateFormatFor(info, 0), isInterpolated);
		final yText = formatValue(pick.values.y, dateFormatFor(info, 1), isInterpolated);
		return hxchart.js.interaction.Tooltip.defaultContent(xText, yText, groupLabelFor(pick, info));
	}

	function customContent(info:TrailInfo<Dynamic, Dynamic>, eventObject:EventObject):Null<Node> {
		final events = info.events;
		if (events == null) {
			return null;
		}
		final onHover = events.onHover;
		if (onHover != null) {
			final returned = onHover(eventObject);
			if (returned != null && returned.render != null) {
				final rendered = asNode(returned.render());
				if (rendered != null) {
					return rendered;
				}
			}
		}
		final customHoverRender = events.customHoverRender;
		if (customHoverRender == null) {
			return null;
		}
		return asNode(customHoverRender());
	}

	static function asNode(value:Any):Null<Node> {
		return Std.isOfType(value, Node) ? cast(value, Node) : null;
	}

	function groupLabelFor(pick:PickResult<Dynamic, Dynamic>, info:TrailInfo<Dynamic, Dynamic>):Null<String> {
		final group = pick.group;
		if (group == null || group == "") {
			return null;
		}
		final style = info.style;
		if (group == DEFAULT_GROUP_NAME && style != null && style.groups != null && Lambda.count(style.groups) <= 1) {
			return null;
		}
		return group;
	}

	function dateFormatFor(info:TrailInfo<Dynamic, Dynamic>, axisIndex:Int):String {
		final axisInfos = info.axisInfo;
		if (axisInfos == null || axisInfos.length <= axisIndex) {
			return DEFAULT_DATE_FORMAT;
		}
		final tickInfo = axisInfos[axisIndex].tickInfo;
		if (Std.isOfType(tickInfo, DateTickInfo)) {
			return cast(tickInfo, DateTickInfo).format;
		}
		return DEFAULT_DATE_FORMAT;
	}

	function formatValue(value:Any, dateFormat:String, isInterpolated:Bool):String {
		if (Std.isOfType(value, Date)) {
			return std.DateTools.format(cast(value, Date), dateFormat);
		}
		if (isInterpolated && Std.isOfType(value, Float)) {
			return Utils.floatToStringPrecision(cast(value, Float), INTERPOLATED_PRECISION);
		}
		return Std.string(value);
	}

	static function pickEquals(first:Null<PickResult<Dynamic, Dynamic>>, second:Null<PickResult<Dynamic, Dynamic>>):Bool {
		if (first == null || second == null) {
			return first == second;
		}
		return first.trailId == second.trailId && first.pointIndex == second.pointIndex && first.groupIndex == second.groupIndex
			&& sameCorePoint(first.corePoint, second.corePoint);
	}

	static function sameCorePoint(first:Null<Point>, second:Null<Point>):Bool {
		if (first == null || second == null) {
			return first == second;
		}
		return first.x == second.x && first.y == second.y;
	}
}
