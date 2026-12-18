package hxchart.js.trails;

import hxchart.core.chart.Invalidation;
import hxchart.core.chart.InvalidationTools;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.styling.TrailStyle.TrailStyleTools;
import hxchart.core.tickinfo.NumericTickInfo;
import hxchart.core.trails.Scatter.ScatterDataPoint;
import hxchart.core.trails.Scatter in ScatterCalc;
import hxchart.core.trails.TrailInfo;
import hxchart.core.trails.TrailTypes;
import hxchart.core.utils.Point;
import hxchart.js.axis.Axis.AxisLayout;
import hxchart.js.plot.TrailFrame;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;
import hxchart.js.render.Shapes;
import hxchart.js.utils.ConvertCoords;
import hxchart.js.utils.PolylineClip;

/**
 * Draws `scatter` as one point per record and `line` as one polyline per group, both over the
 * core `hxchart.core.trails.Scatter` calculation: the core resolves coordinates, visibility, the
 * per-record size/alpha/color and the border style, so this renderer only converts and draws.
 * Hidden groups are skipped in draw and pick. Hover highlights go into the hover layer only.
 */
class Scatter<Tx, Ty> implements TrailRenderer<Tx, Ty> {
	static final LINE_PICK_RADIUS:Float = 5;
	static final HOVER_ALPHA:Float = 0.5;
	static final HOVER_THICKNESS:Float = 1;
	static final HOVER_RADIUS:Float = 2;
	static final HOVER_COLOR:Int = 0x000000;

	public var id:String;
	public var trailInfo:TrailInfo<Tx, Ty>;
	public var hiddenGroups:Map<String, Bool>;
	public final scatterCalc:ScatterCalc<Tx, Ty>;

	final axisLayout:AxisLayout;
	final renderer:Renderer;
	final frameProvider:() -> TrailFrame;
	var hoveredPick:Null<PickResult<Tx, Ty>>;

	public function new(trailInfo:TrailInfo<Tx, Ty>, axisLayout:AxisLayout, renderer:Renderer, frameProvider:() -> TrailFrame, id:String) {
		this.id = id;
		this.trailInfo = trailInfo;
		this.axisLayout = axisLayout;
		this.renderer = renderer;
		this.frameProvider = frameProvider;
		this.scatterCalc = new ScatterCalc(trailInfo, axisLayout.axisCalc, frameProvider().coreCoordinateSystem);
		this.scatterCalc.validateChart();
	}

	public function setTrailInfo(info:TrailInfo<Tx, Ty>):Void {
		trailInfo = info;
		scatterCalc.chartInfo = info;
		if (info.id != null) {
			id = info.id;
		}
	}

	public function refresh(flags:Invalidation):Void {
		if (InvalidationTools.needsData(flags)) {
			scatterCalc.setData(trailInfo.data, trailInfo.style);
		}
		if (InvalidationTools.needsPosition(flags)) {
			scatterCalc.positionData(trailInfo.style);
		}
		if (InvalidationTools.needsRender(flags)) {
			final frame = frameProvider();
			if (trailInfo.type == TrailTypes.line) {
				drawLines(frame);
			} else {
				drawPoints(frame);
			}
		}
	}

	public function pick(local:Point, core:Point, corePerPixel:Float):Null<PickResult<Tx, Ty>> {
		final picked = trailInfo.type == TrailTypes.line ? pickLine(local) : scatterCalc.pick(core, corePerPixel);
		return picked != null && HiddenGroups.isHidden(hiddenGroups, trailInfo.style, picked.groupIndex) ? null : picked;
	}

	public function setHovered(pick:Null<PickResult<Tx, Ty>>):Void {
		hoveredPick = pick;
	}

	public function redrawHover():Void {
		renderer.beginLayer(Layer.hover);
		drawHover();
		renderer.endLayer();
	}

	public function buildEventObject(pick:PickResult<Tx, Ty>):EventObject {
		final record = scatterCalc.dataByGroup[pick.groupIndex][pick.pointIndex];
		return {
			coords: [record.coord],
			values: [record.values.x, record.values.y],
			border: {
				thickness: Global(record.borderThickness),
				color: Global(record.borderColor),
				alpha: Global(record.borderAlpha)
			},
			alpha: record.alpha,
			color: record.color,
			size: record.size,
			render: null
		};
	}

	function drawLines(frame:TrailFrame):Void {
		for (groupIndex => group in scatterCalc.dataByGroup) {
			if (HiddenGroups.isHidden(hiddenGroups, trailInfo.style, groupIndex)) {
				continue;
			}
			if (group.length == 0) {
				continue;
			}
			final first = group[0];
			final points = [for (record in group) ConvertCoords.convertFromCore(frame.coreCoordinateSystem, frame.plotRect, record.coord)];
			for (run in PolylineClip.runsWithin(points, frame.plotRect)) {
				Shapes.polyline(renderer, run, first.size, first.color, first.alpha);
			}
		}
	}

	function drawPoints(frame:TrailFrame):Void {
		final style = trailInfo.style;
		final hasBorder = style != null && style.borderStyle != null;
		for (groupIndex => group in scatterCalc.dataByGroup) {
			if (HiddenGroups.isHidden(hiddenGroups, style, groupIndex)) {
				continue;
			}
			for (record in group) {
				if (!record.allowed) {
					continue;
				}
				final point = ConvertCoords.convertFromCore(frame.coreCoordinateSystem, frame.plotRect, record.coord);
				Shapes.point(renderer, point.x, point.y, record.size, record.color, record.alpha);
				if (hasBorder) {
					Shapes.pointOutline(renderer, point.x, point.y, record.size, record.borderThickness, record.borderColor, record.borderAlpha);
				}
			}
		}
	}

	function pickLine(local:Point):Null<PickResult<Tx, Ty>> {
		final frame = frameProvider();
		for (groupIndex => group in scatterCalc.dataByGroup) {
			if (HiddenGroups.isHidden(hiddenGroups, trailInfo.style, groupIndex)) {
				continue;
			}
			for (vertexIndex in 1...group.length) {
				final picked = pickSegment(local, frame, group, groupIndex, vertexIndex);
				if (picked != null) {
					return picked;
				}
			}
		}
		return null;
	}

	function pickSegment(local:Point, frame:TrailFrame, group:Array<ScatterDataPoint<Tx, Ty>>, groupIndex:Int,
			vertexIndex:Int):Null<PickResult<Tx, Ty>> {
		final previous = group[vertexIndex - 1];
		final current = group[vertexIndex];
		if (!current.allowed && !previous.allowed) {
			return null;
		}
		final from = ConvertCoords.convertFromCore(frame.coreCoordinateSystem, frame.plotRect, previous.coord);
		final to = ConvertCoords.convertFromCore(frame.coreCoordinateSystem, frame.plotRect, current.coord);
		final fraction = projectionFraction(local, from, to);
		final closestX = from.x + fraction * (to.x - from.x);
		final closestY = from.y + fraction * (to.y - from.y);
		final dx = local.x - closestX;
		final dy = local.y - closestY;
		if (dx * dx + dy * dy > LINE_PICK_RADIUS * LINE_PICK_RADIUS) {
			return null;
		}
		final vertex = fraction > 0.5 ? current : previous;
		final vertexIndexAt = fraction > 0.5 ? vertexIndex : vertexIndex - 1;
		final anchor = new Point(previous.coord.x + fraction * (current.coord.x - previous.coord.x),
			previous.coord.y + fraction * (current.coord.y - previous.coord.y));
		return {
			trailId: id,
			pointIndex: vertexIndexAt,
			groupIndex: groupIndex,
			group: TrailStyleTools.groupNameFor(trailInfo.style.groups, groupIndex),
			values: scatterCalc.interpolateValues(previous, current, fraction),
			interpolated: true,
			color: vertex.color,
			alpha: HOVER_ALPHA,
			size: vertex.size,
			borderThickness: vertex.borderThickness,
			corePoint: anchor
		};
	}

	function drawHover():Void {
		final picked = hoveredPick;
		if (picked == null) {
			return;
		}
		final corePoint = picked.corePoint;
		if (corePoint == null) {
			return;
		}
		if (!hasRecord(picked)) {
			return;
		}
		final frame = frameProvider();
		final color:Int = picked.color != null ? picked.color : HOVER_COLOR;
		final thickness:Float = picked.borderThickness != null ? picked.borderThickness : HOVER_THICKNESS;
		final anchor = ConvertCoords.convertFromCore(frame.coreCoordinateSystem, frame.plotRect, corePoint);
		if (trailInfo.type == TrailTypes.line) {
			final zero = ConvertCoords.convertFromCore(frame.coreCoordinateSystem, frame.plotRect, new Point(corePoint.x, zeroCoreY()));
			renderer.beginPath();
			renderer.moveTo(anchor.x, anchor.y);
			renderer.lineTo(anchor.x, zero.y);
			renderer.stroke(thickness, color, HOVER_ALPHA);
			return;
		}
		final radius:Float = picked.size != null ? picked.size : HOVER_RADIUS;
		final alpha:Float = picked.alpha != null ? picked.alpha : HOVER_ALPHA;
		Shapes.point(renderer, anchor.x, anchor.y, radius, color, alpha);
		Shapes.pointOutline(renderer, anchor.x, anchor.y, radius, thickness, color, HOVER_ALPHA);
	}

	function hasRecord(pick:PickResult<Tx, Ty>):Bool {
		if (pick.groupIndex < 0 || pick.groupIndex >= scatterCalc.dataByGroup.length) {
			return false;
		}
		final group = scatterCalc.dataByGroup[pick.groupIndex];
		return pick.pointIndex >= 0 && pick.pointIndex < group.length;
	}

	function zeroCoreY():Float {
		final axesInfo = axisLayout.axisCalc.axesInfo;
		if (axesInfo.length < 2) {
			return 0;
		}
		final yInfo = axesInfo[1];
		final tickSpan = yInfo.tickSpanLength();
		var fraction = 0.0;
		if (Std.isOfType(yInfo.tickInfo, NumericTickInfo)) {
			final numeric = cast(yInfo.tickInfo, NumericTickInfo);
			if (numeric.max != numeric.min) {
				fraction = (0 - numeric.min) / (numeric.max - numeric.min);
				fraction = fraction < 0 ? 0 : (fraction > 1 ? 1 : fraction);
			}
		}
		return yInfo.start.y + yInfo.tickMargin + fraction * tickSpan;
	}

	static function projectionFraction(local:Point, from:Point, to:Point):Float {
		final dx = to.x - from.x;
		final dy = to.y - from.y;
		final lengthSq = dx * dx + dy * dy;
		if (lengthSq == 0) {
			return 0;
		}
		final fraction = ((local.x - from.x) * dx + (local.y - from.y) * dy) / lengthSq;
		return fraction < 0 ? 0 : (fraction > 1 ? 1 : fraction);
	}
}
