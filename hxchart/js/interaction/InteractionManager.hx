package hxchart.js.interaction;

import hxchart.core.events.ChartEvent;
import hxchart.core.events.EventBus;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.spec.InteractionSpec;
import hxchart.core.tickinfo.DateTickInfo;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;
import hxchart.core.utils.Utils;
import hxchart.js.plot.Chart;
import hxchart.js.trails.TrailRenderer;
import hxchart.js.utils.ConvertCoords;
import js.html.Node;
import js.html.PointerEvent;

private typedef PickHit = {
	renderer:TrailRenderer<Dynamic, Dynamic>,
	pick:PickResult<Dynamic, Dynamic>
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

	final chart:Chart<Dynamic, Dynamic>;
	final bus:EventBus<Dynamic, Dynamic>;
	final tooltip:Null<Tooltip>;
	final handlePointerMove:PointerEvent->Void;
	final handlePointerLeave:PointerEvent->Void;
	final handleClick:PointerEvent->Void;

	var currentOwner:Null<TrailRenderer<Dynamic, Dynamic>>;
	var currentPick:Null<PickResult<Dynamic, Dynamic>>;
	var currentContent:Null<Node>;

	public function new(chart:Chart<Dynamic, Dynamic>, bus:EventBus<Dynamic, Dynamic>, interactions:Array<InteractionSpec>) {
		this.chart = chart;
		this.bus = bus;
		tooltip = interactions.contains(InteractionSpec.Tooltip) ? new Tooltip(chart.container) : null;
		handlePointerMove = event -> updateHover(localPosition(event));
		handlePointerLeave = _ -> leaveChart();
		handleClick = event -> clickAt(localPosition(event));
		chart.container.addEventListener("pointermove", handlePointerMove);
		chart.container.addEventListener("pointerleave", handlePointerLeave);
		chart.container.addEventListener("click", handleClick);
	}

	/** Unregisters the listeners and removes the tooltip; called by the chart on destroy. */
	public function destroy():Void {
		chart.container.removeEventListener("pointermove", handlePointerMove);
		chart.container.removeEventListener("pointerleave", handlePointerLeave);
		chart.container.removeEventListener("click", handleClick);
		final currentTooltip = tooltip;
		if (currentTooltip != null) {
			currentTooltip.destroy();
		}
		currentOwner = null;
		currentPick = null;
		currentContent = null;
	}

	function updateHover(local:Point):Void {
		final found = pickAt(local);
		if (found == null) {
			if (currentOwner != null) {
				clearHover();
				bus.dispatch(ChartEvent.Leave);
			}
			return;
		}
		final isNew = found.renderer != currentOwner || !pickEquals(currentPick, found.pick);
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
		clearHover();
		bus.dispatch(ChartEvent.Leave);
	}

	function clickAt(local:Point):Void {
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

	function applyHover(renderer:TrailRenderer<Dynamic, Dynamic>, pick:PickResult<Dynamic, Dynamic>):Void {
		final previous = currentOwner;
		currentOwner = renderer;
		currentPick = pick;
		for (trail in chart.trails) {
			trail.setHovered(trail == renderer ? pick : null);
		}
		if (previous != null && previous != renderer) {
			previous.redrawHover();
		}
		renderer.redrawHover();
	}

	function clearHover():Void {
		final owner = currentOwner;
		for (trail in chart.trails) {
			trail.setHovered(null);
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

	function localPosition(event:PointerEvent):Point {
		final rect = chart.container.getBoundingClientRect();
		return new Point(event.clientX - rect.left, event.clientY - rect.top);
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
